import HanGraphCore
import SwiftUI
import UserNotifications

@MainActor @Observable
final class DailyWordNotifications: NSObject, UNUserNotificationCenterDelegate {
    struct Destination: Identifiable { let id: String }
    var destination: Destination?
    private(set) var denied = false
    private(set) var scheduled = false
    private let center = UNUserNotificationCenter.current()
    private static let prefix = "dailyWord."
    private var refreshTask: Task<Void, Never>?

    override init() {
        super.init()
        center.delegate = self
    }

    func refresh(enabled: Bool, model: AppModel) {
        let previous = refreshTask
        previous?.cancel()
        refreshTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                try await update(enabled: enabled, dictionary: model.dictionary)
            } catch {
                if !Task.isCancelled { model.report(error) }
            }
        }
    }

    private func update(enabled: Bool, dictionary: SQLiteDictionary) async throws {
        let identifiers = (1...31).map { Self.prefix + String($0) }
        guard enabled else {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            scheduled = false
            return
        }
        var status = await center.notificationSettings().authorizationStatus
        try Task.checkCancellation()
        if status == .notDetermined {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        try Task.checkCancellation()
        denied = status == .denied
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            scheduled = false
            return
        }
        let words = try await dictionary.dailyWords()
        let upcoming = DailyWord.upcoming(words, after: .now)
        let pending = await center.pendingNotificationRequests()
        for word in upcoming {
            try Task.checkCancellation()
            let id = Self.prefix + String(word.day)
            if let current = pending.first(where: { $0.identifier == id }),
               current.content.title == word.title, current.content.body == word.meaning,
               current.content.userInfo["entry"] as? String == word.entry.id { continue }
            let content = UNMutableNotificationContent()
            content.title = word.title
            content.body = word.meaning
            content.sound = .default
            content.userInfo = ["entry": word.entry.id]
            let components = DateComponents(calendar: Calendar(identifier: .gregorian), day: word.day,
                                            hour: DailyWord.hour, minute: 0)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
        let installed = await center.pendingNotificationRequests().map(\.identifier)
        scheduled = Set(identifiers).isSubset(of: installed)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let id = response.notification.request.content.userInfo["entry"] as? String else { return }
        await MainActor.run { destination = Destination(id: id) }
    }
}
