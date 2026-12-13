import XCTest

@MainActor
final class HanGraphUITests: XCTestCase {
    func testSaveSentenceAndCharactersThenReview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tab("Lists", localized: "Lists", app: app)
        app.buttons["Grammatical Particles (1,174)"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "地, de")).firstMatch.tap()
        let translation = app.staticTexts["translation-0"]
        XCTAssertTrue(translation.waitForExistence(timeout: 5))
        XCTAssertEqual(translation.label, "A light rain is falling gently.")
        XCTAssertTrue(app.buttons["example-0-4"].label.contains("de"))
        app.swipeUp(velocity: .slow)
        capture("Sentence playback", app)
        let play = app.buttons["playExample-0"]
        if play.exists {
            play.tap()
            XCTAssertEqual(play.label, "Stop")
        }
        app.buttons["addExample-0"].tap()
        XCTAssertTrue(app.buttons["wholeSentence"].waitForExistence(timeout: 4))
        func create(_ name: String) {
            app.buttons["New List"].tap()
            let alert = app.alerts["New List"]
            alert.textFields["Name"].typeText(name)
            alert.buttons["Add"].tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name))
                .firstMatch.waitForExistence(timeout: 4))
        }
        create("Sentences")
        app.buttons["select-U+96E8"].tap()
        app.buttons["select-U+8F7B"].tap()
        capture("Sentence selection", app)
        create("Characters to learn")
        app.buttons["Done"].tap()
        app.buttons["BackButton"].tap()
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["Characters to learn (2)"].waitForExistence(timeout: 5))
        app.buttons["Sentences (1)"].tap()
        app.buttons["reviewList"].tap()
        let card = app.descendants(matching: .any).matching(identifier: "reviewCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        card.tap()
        let answer = card.staticTexts["reviewMeaning"]
        XCTAssertTrue(answer.waitForExistence(timeout: 4))
        XCTAssertEqual(answer.label, "A light rain is falling gently.")
        capture("Sentence card", app)
    }

    func testGrammarGroupExamplesAndBackSideSwipes() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tab("Lists", localized: "Lists", app: app)
        app.buttons["Grammatical Particles (1,174)"].tap()
        let play = app.buttons["reviewGroup-Core particles"]
        XCTAssertTrue(play.waitForExistence(timeout: 8), app.debugDescription)
        capture("Grammar sections", app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "地, de")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["地"].waitForExistence(timeout: 4))
        for _ in 0..<3 {
            if app.buttons["example-0-2"].isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(app.buttons["example-0-2"].isHittable, app.debugDescription)
        XCTAssertTrue(app.buttons["example-0-3"].isHittable)
        capture("Grammar examples", app)
        for (id, glyph) in [("example-0-2", "轻"), ("example-0-3", "轻"), ("example-0-1", "雨")] {
            app.buttons[id].tap()
            XCTAssertTrue(app.navigationBars[glyph].waitForExistence(timeout: 5))
            app.buttons["BackButton"].tap()
            XCTAssertTrue(app.navigationBars["地"].waitForExistence(timeout: 5))
        }
        app.buttons["BackButton"].tap()
        play.tap()
        let card = app.descendants(matching: .any).matching(identifier: "reviewCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Core particles"].exists)
        for (x, count) in [(0.04, "29"), (0.96, "28")] {
            card.tap()
            let meaning = card.staticTexts["reviewMeaning"].firstMatch
            XCTAssertTrue(meaning.waitForExistence(timeout: 4), app.debugDescription)
            capture("Revealed group card " + count, app)
            let start = meaning.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.20))
            let finish = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.56))
            start.press(forDuration: 0.12, thenDragTo: finish)
            XCTAssertTrue(app.staticTexts[count].waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(meaning.exists)
        }
        app.buttons["Close"].tap()
        app.buttons["grammarGroup-Core particles"].tap()
        app.buttons["Interrogatives"].firstMatch.tap()
        let questions = app.buttons["reviewGroup-Interrogatives"]
        XCTAssertTrue(questions.waitForExistence(timeout: 5))
        questions.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Interrogatives"].exists)
        XCTAssertTrue(app.staticTexts["30"].exists)
    }

    func testScrollableAnswerCanOpenDetailsAndSwipeFromTheDefinition() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tab("Lists", localized: "Lists", app: app)
        app.buttons["Grammatical Particles (1,174)"].tap()
        app.buttons["grammarGroup-Core particles"].tap()
        app.buttons["Particles and nominalizers"].firstMatch.tap()
        let play = app.buttons["reviewGroup-Particles and nominalizers"]
        XCTAssertTrue(play.waitForExistence(timeout: 6))
        play.tap()
        let card = app.descendants(matching: .any).matching(identifier: "reviewCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 7))
        XCTAssertTrue(card.staticTexts["者"].exists)
        card.tap()
        let meaning = card.staticTexts["reviewMeaning"].firstMatch
        XCTAssertTrue(meaning.waitForExistence(timeout: 4))
        XCTAssertTrue(card.scrollViews.firstMatch.exists)
        capture("Long answer", app)
        let start = meaning.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.14))
        start.tap()
        XCTAssertTrue(app.navigationBars["者"].waitForExistence(timeout: 5))
        app.buttons["closeReviewEntry"].tap()
        XCTAssertTrue(meaning.waitForExistence(timeout: 4))
        start.press(forDuration: 0.12, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.59)))
        XCTAssertTrue(app.staticTexts["29"].waitForExistence(timeout: 5))
        XCTAssertFalse(meaning.exists)
    }

    func testPhoneticGroupsAndJapaneseForms() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tab("Chars", localized: "Chars", app: app)
        app.buttons["phoneticComponents"].tap()
        let input = app.searchFields.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 8), app.debugDescription)
        input.tap()
        input.typeText("qing1\n")
        let qing = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "情,")).firstMatch
        XCTAssertTrue(qing.waitForExistence(timeout: 6), app.debugDescription)
        capture("Phonetic groups", app)
        qing.tap()
        XCTAssertTrue(app.navigationBars["情"].waitForExistence(timeout: 5))
        tapRow("phoneticGroup", in: app)
        XCTAssertTrue(qing.waitForExistence(timeout: 5))
        capture("Shared phonetic component", app)
        tab("Search", localized: "Search", app: app)
        search("tu2", app: app)
        let form = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "图,")).firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        form.tap()
        tapRow("japaneseForm-U+56F3", in: app)
        XCTAssertTrue(app.navigationBars["図"].waitForExistence(timeout: 5))
    }

    func testParticleListAndDailyWord() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tab("Lists", localized: "Lists", app: app)
        let particles = app.buttons["Grammatical Particles (1,174)"]
        XCTAssertTrue(particles.waitForExistence(timeout: 5), app.debugDescription)
        particles.tap()
        XCTAssertTrue(app.buttons["reviewList"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["reviewList"].isEnabled)
        let firstRow = ["的", "地", "得", "了", "着", "过"].map {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", $0 + ",")).firstMatch
        }
        XCTAssertTrue(firstRow[0].waitForExistence(timeout: 5))
        XCTAssertTrue(firstRow[0].label.contains("de"))
        XCTAssertEqual(firstRow[0].frame.midY, firstRow[4].frame.midY, accuracy: 2)
        XCTAssertGreaterThan(firstRow[5].frame.midY, firstRow[4].frame.midY)
        XCTAssertGreaterThan(firstRow[4].frame.minX, firstRow[0].frame.minX)
        capture("Grammatical Particles", app)
        firstRow[0].tap()
        XCTAssertTrue(app.navigationBars["的"].waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        app.buttons["reviewList"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["reviewCard"].firstMatch.waitForExistence(timeout: 12))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["reviewList"].waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        app.buttons["Settings"].tap()
        let toggle = app.switches["dailyWordToggle"].firstMatch.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        if toggle.value as? String == "1" { toggle.tap() }
        toggle.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
            .matching(NSPredicate(format: "label IN %@", ["Allow", "İzin Ver"])).firstMatch
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        let time = app.staticTexts["dailyWordTime"].firstMatch
        XCTAssertTrue(time.waitForExistence(timeout: 10) || app.switches["dailyWordToggle"].label.contains("09:00"), app.debugDescription)
        capture("Daily word schedule", app)
        toggle.tap()
        XCTAssertTrue(time.waitForNonExistence(timeout: 5))
    }

    func testListFilesCanBeExportedAndImported() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let name = "Transfer \(UUID().uuidString.prefix(6))"
        tab("Lists", localized: "Lists", app: app)
        app.buttons["New List"].tap()
        let newList = app.alerts["New List"]
        newList.textFields["Name"].tap()
        newList.textFields["Name"].typeText(name)
        newList.buttons["Add"].tap()
        let lists = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name))
        let original = lists.firstMatch
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        original.tap()
        let listTitle = app.navigationBars[name]
        XCTAssertTrue(listTitle.waitForExistence(timeout: 5))
        app.buttons["Add Entry"].tap()
        search("guo2", app: app)
        tapTraditionalGuo(app)
        let review = app.buttons["reviewList"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertTrue(review.isEnabled)
        app.buttons["List actions"].tap()
        app.buttons["Export List"].tap()

        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 8), app.debugDescription)
        if !save.isEnabled { app.staticTexts["On My iPhone"].firstMatch.tap() }
        XCTAssertTrue(save.isEnabled, app.debugDescription)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), app.debugDescription)

        XCTAssertTrue(listTitle.waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        app.buttons["List actions"].tap()
        app.buttons["Import List"].tap()
        let file = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "HanGraph - \(name)")).firstMatch
        if !file.waitForExistence(timeout: 3) { app.buttons["Recents"].firstMatch.tap() }
        XCTAssertTrue(file.waitForExistence(timeout: 8), app.debugDescription)
        let document = app.cells.containing(.staticText, identifier: file.label).firstMatch
        if document.exists { document.tap() } else { file.tap() }

        let imported = lists.element(boundBy: 1)
        XCTAssertTrue(imported.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(imported.label, original.label)
        imported.tap()
        XCTAssertTrue(listTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(review.isEnabled)
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "國")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
    }

    func testWordCharactersOpenInHeadwordOrder() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        search("zhong1 guo2", app: app)
        let word = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "中国")).firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        word.tap()
        XCTAssertTrue(app.navigationBars["中国"].waitForExistence(timeout: 5))
        let first = app.buttons["wordCharacter-0"]
        let second = app.buttons["wordCharacter-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(first.label.hasPrefix("中"))
        XCTAssertTrue(second.label.hasPrefix("国"))
        XCTAssertLessThan(first.frame.minY, second.frame.minY)
        tapRow("wordCharacter-1", in: app)
        XCTAssertTrue(app.navigationBars["国"].waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["中国"].waitForExistence(timeout: 5))
        XCTAssertTrue(second.waitForExistence(timeout: 5))
    }

    func testCompoundReadingsInCharacterAndMoreWords() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        search("guo2", app: app)
        let character = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "国,")).firstMatch
        XCTAssertTrue(character.waitForExistence(timeout: 5))
        character.tap()
        XCTAssertTrue(app.navigationBars["国"].waitForExistence(timeout: 5))
        let compound = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "中国, Zhōng guó")
        ).firstMatch
        for _ in 0..<5 {
            if compound.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(compound.isHittable, app.debugDescription)
        capture("Character compounds", app)
        tapRow("More Words", in: app)
        XCTAssertTrue(app.navigationBars["Words"].waitForExistence(timeout: 5))
        XCTAssertTrue(compound.waitForExistence(timeout: 5))
        capture("More words", app)
        compound.tap()
        XCTAssertTrue(app.navigationBars["中国"].waitForExistence(timeout: 5))
    }

    func testPinyinChartUsesEnglishAndRemembersMergedScope() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Search"].waitForExistence(timeout: 5))
        tab("Pinyin Chart", localized: "Pinyin Chart", app: app)
        XCTAssertTrue(app.navigationBars["Pinyin Chart"].waitForExistence(timeout: 5))
        let scope = app.buttons["pinyinScope"]
        XCTAssertTrue(scope.waitForExistence(timeout: 5))
        scope.tap()
        app.buttons["pinyinScope-all"].tap()
        app.buttons["Done"].tap()

        let query = app.textFields["pinyinQuery"]
        XCTAssertEqual(query.placeholderValue, "Search Pinyin")
        tapRow("pinyin-initial-g", in: app)
        XCTAssertTrue(app.buttons["pinyin-final-a"].isEnabled)
        XCTAssertFalse(app.buttons["pinyin-final-i"].isEnabled)
        tapRow("pinyin-final-a", in: app)
        capture("Pinyin initial and final", app)
        for _ in 0..<4 where !query.isHittable { app.swipeDown() }
        query.tap()
        query.typeText("guo2\n")
        tapRow("pinyinCharacter-2-U+56FD", in: app)
        XCTAssertTrue(app.navigationBars["国"].waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["Pinyin Chart"].waitForExistence(timeout: 5))
        let character = app.buttons["pinyinCharacter-2-U+56FD"]
        XCTAssertTrue(character.waitForExistence(timeout: 5))
        capture("Pinyin numbered-tone results", app)
        character.press(forDuration: 0.7)
        app.buttons["Add to List"].tap()
        app.buttons["Favorites"].tap()
        XCTAssertTrue(app.images["In List"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        for _ in 0..<5 where !scope.isHittable { app.swipeDown() }
        scope.tap()
        app.buttons["pinyinScope-saved-favorites"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["pinyin-initial-g"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["pinyin-initial-g"].isEnabled)
        XCTAssertFalse(app.buttons["pinyin-initial-b"].isEnabled)
        XCTAssertTrue(scope.label.contains("Favorites"))
        XCTAssertTrue(scope.label.contains("1 character"))

        scope.tap()
        app.buttons["pinyinScope-joyoMandarin"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(scope.label.contains("2 collections"))

        app.terminate()
        app.launch()
        tab("Pinyin Chart", localized: "Pinyin Chart", app: app)
        XCTAssertTrue(scope.waitForExistence(timeout: 5))
        XCTAssertTrue(scope.label.contains("2 collections"))
    }

    func testJoyoMandarinListOpensCharacterAndKeepsListOnBack() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        tab("Lists", localized: "Listeler", app: app)
        let list = app.buttons["joyoMandarinList"]
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertTrue(list.label.contains("2,136") || list.label.contains("2136"))
        list.tap()

        let title = app.navigationBars["Jōyō × Mandarin"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "我")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.navigationBars["我"].waitForExistence(timeout: 5))
        let play = app.buttons["playMandarin"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "Play synthesized Mandarin")
        play.tap()
        XCTAssertTrue(app.navigationBars["我"].exists)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.buttons["reviewList"].tap()
        let reveal = app.buttons["Show Answer"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Jōyō × Mandarin"].exists)
        reveal.tap()
        XCTAssertTrue(reveal.waitForNonExistence(timeout: 5))
        dragReviewCard(app, to: 0.88, 0.49)
        XCTAssertTrue(reveal.waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
    }

    func testFrequencyReviewFromMenuAndGridSharesProgress() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tab("Chars", localized: "Chars", app: app)
        let play = app.buttons["reviewBand-1"]
        XCTAssertTrue(play.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.buttons["characterRange-1"].label, "1–99")
        XCTAssertTrue(app.buttons["reviewBand-500"].exists)
        capture("Frequency review menu", app)
        let card = app.descendants(matching: .any).matching(identifier: "reviewCard").firstMatch
        play.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["1–99"].exists)
        XCTAssertTrue(card.staticTexts["我"].exists)
        card.tap()
        XCTAssertTrue(card.staticTexts["reviewMeaning"].waitForExistence(timeout: 4))
        capture("Frequency answer", app)
        dragReviewCard(app, to: 0.94, 0.5)
        XCTAssertTrue(card.staticTexts["的"].waitForExistence(timeout: 4))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Chars"].waitForExistence(timeout: 5))
        app.buttons["characterRange-1"].tap()
        XCTAssertTrue(app.navigationBars["1–99"].waitForExistence(timeout: 5))
        capture("Frequency grid", app)
        app.navigationBars["1–99"].buttons["reviewBand-1"].tap()
        XCTAssertTrue(card.staticTexts["的"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Close"].tap()
        app.buttons["BackButton"].tap()
        app.buttons["reviewBand-100"].tap()
        XCTAssertTrue(card.staticTexts["打"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["100–249"].exists)
    }

    func testCharacterGridOpensEntryAndReturnsToSameRange() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        tab("Chars", localized: "Karakterler", app: app)
        let range = app.buttons["characterRange-1"]
        XCTAssertTrue(range.waitForExistence(timeout: 5))
        range.tap()

        let first = app.buttons["我"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.navigationBars["我"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Mandarin"].waitForExistence(timeout: 5))

        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["1–99"].waitForExistence(timeout: 5))
        let second = app.buttons["的"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        second.tap()
        XCTAssertTrue(app.navigationBars["的"].waitForExistence(timeout: 5))

        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["1–99"].waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        let joyo = app.buttons["Jōyō"]
        XCTAssertTrue(joyo.waitForExistence(timeout: 5))
        joyo.tap()
        XCTAssertTrue(app.navigationBars["Jōyō"].waitForExistence(timeout: 5))
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.navigationBars["我"].waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["Jōyō"].waitForExistence(timeout: 5))
    }

    func testJoyoSoundOpensProposedEvidence() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        search("shan1", app: app)
        let character = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "山")).firstMatch
        XCTAssertTrue(character.waitForExistence(timeout: 5))
        character.tap()
        XCTAssertTrue(app.navigationBars["山"].waitForExistence(timeout: 5))

        let sound = app.buttons["Sound"].firstMatch
        if !sound.isHittable { app.swipeUp() }
        sound.tap()
        XCTAssertTrue(app.navigationBars["Sound"].waitForExistence(timeout: 5))

        let proposed = app.buttons["proposedCoda-korean"]
        if !proposed.isHittable { app.swipeUp() }
        XCTAssertTrue(proposed.waitForExistence(timeout: 5))
        capture("Jōyō Sound", app)
        proposed.tap()
        XCTAssertTrue(app.navigationBars["Proposed"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["srean"].exists)
        XCTAssertTrue(app.staticTexts["산"].exists)
        capture("Proposed evidence", app)
        app.buttons["Sources"].tap()
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5), app.debugDescription)
        let citation = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@", "The Accent of Sino-Korean Words in South Kyengsang Korean"
        )).firstMatch
        XCTAssertTrue(citation.waitForExistence(timeout: 5), app.debugDescription)
    }

    func testNestedDictionaryEntriesOpenImmediatelyAndPreserveBackStack() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        search("guo2", app: app)
        tapTraditionalGuo(app)
        XCTAssertTrue(app.navigationBars["國"].waitForExistence(timeout: 5))
        tapRow("Form", in: app)
        XCTAssertTrue(app.navigationBars["Form"].waitForExistence(timeout: 5))
        tapRow("variant-U+56FD/kSimplifiedVariant", in: app)
        XCTAssertTrue(app.navigationBars["国"].waitForExistence(timeout: 5))
        tapRow("Sources", in: app)
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))

        for screen in ["国", "Form", "國"] {
            app.buttons["BackButton"].tap()
            XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5))
        }

        tapRow("Sound", in: app)
        XCTAssertTrue(app.navigationBars["Sound"].waitForExistence(timeout: 5))
        tapRow("soundPattern-mc-k-ko-k", in: app)
        XCTAssertTrue(app.navigationBars["Evidence"].waitForExistence(timeout: 5))
        tapRow("soundExample-U+6728", in: app)
        XCTAssertTrue(app.navigationBars["木"].waitForExistence(timeout: 5))
        tapRow("Form", in: app)
        XCTAssertTrue(app.navigationBars["Form"].waitForExistence(timeout: 5))
        for screen in ["木", "Evidence", "Sound", "國"] {
            app.buttons["BackButton"].tap()
            XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5))
        }
    }

    func testDictionaryListsGridAndStudy() {
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        tab("Lists", localized: "Listeler", app: app)
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 6))
        app.buttons["New List"].tap()
        let alert = app.alerts["New List"]
        alert.textFields["Name"].tap()
        alert.textFields["Name"].typeText("Characters")
        alert.buttons["Add"].tap()
        let list = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Characters")).firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        capture("Lists", app)
        list.tap()
        app.buttons["Add Entry"].tap()
        search("guo2", app: app)
        tapTraditionalGuo(app)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "國")).firstMatch.waitForExistence(timeout: 5))
        capture("List detail", app)
        tapTraditionalGuo(app)
        XCTAssertTrue(app.navigationBars["國"].waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["Characters"].waitForExistence(timeout: 5))

        tab("Chars", localized: "Karakterler", app: app)
        XCTAssertTrue(app.navigationBars["Chars"].waitForExistence(timeout: 4))
        let firstRange = app.buttons["characterRange-1"]
        XCTAssertTrue(firstRange.waitForExistence(timeout: 5))
        XCTAssertEqual(firstRange.label, "1–99")
        XCTAssertEqual(app.buttons["characterRange-500"].label, "500–1000")
        XCTAssertEqual(app.buttons["characterRange-1001"].label, "1001–1500")
        capture("Character ranges", app)
        firstRange.tap()
        XCTAssertTrue(app.navigationBars["1–99"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["我"].waitForExistence(timeout: 4))
        capture("Character grid", app)

        tab("Search", localized: "Ara", app: app)
        search("guo2", app: app)
        tapTraditionalGuo(app)
        XCTAssertTrue(app.staticTexts["Sino-Korean"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["국"].exists)
        XCTAssertFalse(app.staticTexts["Japanese Kun"].exists)
        app.buttons["Favorite"].tap()
        XCTAssertTrue(app.buttons["Remove favorite"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["addEntryToList"].exists)
        XCTAssertFalse(app.buttons["addToStudy"].exists)

        let sound = app.buttons.matching(NSPredicate(format: "label == %@", "Sound")).firstMatch
        if !sound.isHittable { app.swipeUp() }
        sound.tap()
        let navigation = app.navigationBars["Sound"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 5))
        capture("Sound", app)

        tab("Study", localized: "Çalış", app: app)
        let studyList = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Characters")).firstMatch
        XCTAssertTrue(studyList.waitForExistence(timeout: 5))
        studyList.tap()
        let review = app.buttons["reviewList"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.tap()
        let reveal = app.buttons["Show Answer"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 5))
        capture("Study front", app)
        reveal.tap()
        XCTAssertTrue(reveal.waitForNonExistence(timeout: 5))
        capture("Study answer", app)
        dragReviewCard(app, to: 0.88, 0.49)
        XCTAssertTrue(app.staticTexts["Done"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()

        app.terminate()
        app.launch()
        tab("Lists", localized: "Listeler", app: app)
        XCTAssertTrue(list.waitForExistence(timeout: 4))
        let favorite = app.staticTexts.matching(NSPredicate(format: "label == %@", "Favorites (1)")).firstMatch
        XCTAssertTrue(favorite.waitForExistence(timeout: 4))
    }

    func testCustomListStudiesAndDeletesWithSwipeActions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HANGRAPH_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let name = "Mandarin Practice"
        tab("Lists", localized: "Listeler", app: app)
        app.buttons["New List"].tap()
        let alert = app.alerts["New List"]
        alert.textFields["Name"].tap()
        alert.textFields["Name"].typeText(name)
        alert.buttons["Add"].tap()
        let list = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        list.tap()
        let review = app.buttons["reviewList"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertFalse(review.isEnabled)
        app.buttons["Add Entry"].tap()
        search("guo2", app: app)
        tapTraditionalGuo(app)
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5))

        tab("Search", localized: "Ara", app: app)
        search("zhong1 guo2", app: app)
        let word = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "中国")).firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        word.tap()
        XCTAssertTrue(app.navigationBars["中国"].waitForExistence(timeout: 5))
        let playWord = app.buttons["playMandarin"]
        XCTAssertTrue(playWord.waitForExistence(timeout: 5))
        XCTAssertEqual(playWord.label, "Play synthesized Mandarin")
        playWord.tap()
        XCTAssertTrue(app.navigationBars["中国"].exists)
        XCTAssertFalse(app.alerts["HanGraph"].exists)
        app.buttons["addEntryToList"].tap()
        let membership = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(membership.waitForExistence(timeout: 5))
        membership.tap()
        XCTAssertTrue(app.images["In List"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        tab("Lists", localized: "Listeler", app: app)
        if !app.navigationBars[name].exists { list.tap() }
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        XCTAssertTrue(review.isEnabled)
        capture("Custom list with Review", app)
        review.tap()
        let reveal = app.buttons["Show Answer"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["國"].exists)
        capture("List review front", app)
        let card = app.descendants(matching: .any).matching(identifier: "reviewCard").firstMatch
        dragReviewCard(app, to: 0.44, 0.18)
        XCTAssertTrue(app.staticTexts["國"].exists)
        let cardCenter = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        cardCenter.tap()
        XCTAssertTrue(reveal.waitForNonExistence(timeout: 5))
        let characterAnswer = card.staticTexts["reviewMeaning"]
        XCTAssertTrue(characterAnswer.waitForExistence(timeout: 5))
        XCTAssertEqual(characterAnswer.label, "nation, country, nation-state")
        XCTAssertEqual(card.staticTexts["reviewMandarin"].label, "guó")
        for grade in ["Again", "Hard", "Good", "Easy"] {
            XCTAssertFalse(app.buttons[grade].exists)
        }
        capture("List review answer", app)
        characterAnswer.tap()
        XCTAssertTrue(app.navigationBars["國"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["addEntryToList"].waitForExistence(timeout: 5))
        tapRow("Form", in: app)
        XCTAssertTrue(app.navigationBars["Form"].waitForExistence(timeout: 5))
        tapRow("variant-U+56FD/kSimplifiedVariant", in: app)
        XCTAssertTrue(app.navigationBars["国"].waitForExistence(timeout: 5))
        for screen in ["Form", "國"] {
            let back = app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.last(where: \.isHittable)
            XCTAssertNotNil(back, app.debugDescription)
            back?.tap()
            XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5))
        }
        app.buttons["closeReviewEntry"].tap()
        XCTAssertTrue(characterAnswer.waitForExistence(timeout: 5))
        XCTAssertFalse(reveal.exists)

        dragReviewCard(app, to: 0.03, 0.48)
        XCTAssertTrue(app.staticTexts["中国"].waitForExistence(timeout: 5))
        reveal.tap()
        let wordAnswer = card.staticTexts["reviewMeaning"]
        XCTAssertTrue(wordAnswer.waitForExistence(timeout: 5))
        XCTAssertEqual(wordAnswer.label, "China")
        XCTAssertEqual(card.staticTexts["reviewMandarin"].label, "Zhōng guó")
        wordAnswer.tap()
        XCTAssertTrue(app.navigationBars["中国"].waitForExistence(timeout: 5))
        app.buttons["closeReviewEntry"].tap()
        XCTAssertTrue(wordAnswer.waitForExistence(timeout: 5))
        dragReviewCard(app, to: 0.88, 0.49)
        XCTAssertTrue(app.staticTexts["Done"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()

        XCTAssertTrue(word.waitForExistence(timeout: 5))
        word.swipeRight(velocity: .slow)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), app.debugDescription)
        capture("Swipe right on entry", app)
        delete.tap()
        XCTAssertTrue(word.waitForNonExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        list.swipeLeft(velocity: .slow)
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        capture("Swipe left on list", app)
        delete.tap()
        let confirm = app.buttons["Delete List"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(list.waitForNonExistence(timeout: 5))
    }

    private func tapRow(_ label: String, in app: XCUIApplication) {
        let row = app.buttons[label].firstMatch
        for _ in 0..<6 {
            if row.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(row.isHittable, app.debugDescription)
        row.tap()
    }

    private func dragReviewCard(_ app: XCUIApplication, to x: CGFloat, _ y: CGFloat) {
        let card = app.descendants(matching: .any).matching(identifier: "reviewCard").firstMatch
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.38))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        start.press(forDuration: 0.12, thenDragTo: end)
    }

    private func tab(_ label: String, localized: String, app: XCUIApplication) {
        let control = app.descendants(matching: .any).matching(
            NSPredicate(format: "(label == %@ OR label == %@) AND elementType IN %@",
                        label, localized, [XCUIElement.ElementType.button.rawValue,
                                           XCUIElement.ElementType.radioButton.rawValue])
        ).firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5), app.debugDescription)
        control.tap()
    }

    private func search(_ value: String, app: XCUIApplication) {
        let input = app.searchFields.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(value)
    }

    private func tapTraditionalGuo(_ app: XCUIApplication) {
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "國", "guó")
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        row.tap()
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
