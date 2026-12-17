import XCTest

// MARK: - Chat-tab UI flows

nonisolated final class ChatTabUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        DispatchQueue.main.sync { XCUIApplication().terminate() }
    }

    @MainActor
    private func launchToChat() -> XCUIApplication {
        let app = XCUIApplication()

        app.launchArguments += ["--uitesting", "-hasSeenOnboarding", "YES"]
        app.launchEnvironment["STUDY_LOCAL_MODELS"] = "0"
        app.launch()

        _ = app.windows.firstMatch.waitForExistence(timeout: 10)

        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(app.textFields["chat.composer.field"]
            .waitForExistence(timeout: 30), "Composer field should exist on the Chat tab")
        return app
    }

    @MainActor
    func testSendEnablesOnlyWithText() throws {
        let app = launchToChat()
        let field = app.textFields["chat.composer.field"]
        let send = app.buttons["chat.composer.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        XCTAssertFalse(send.isEnabled, "Send must be disabled with an empty composer")

        field.click()
        field.typeText("hello there")
        XCTAssertTrue(send.isEnabled, "Send must enable once text is present")

        field.typeKey("a", modifierFlags: .command)
        field.typeKey(.delete, modifierFlags: [])
        XCTAssertFalse(send.isEnabled, "Send must disable again when cleared")
    }

    /// ⌘F opens the in-conversation search bar; Done closes it.
    @MainActor
    func testSearchBarTogglesWithCmdF() throws {
        let app = launchToChat()
        app.typeKey("f", modifierFlags: .command)
        let searchField = app.textFields["Find in conversation…"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 3), "⌘F should open the search bar")

        app.buttons["Done"].firstMatch.click()
        XCTAssertFalse(searchField.waitForExistence(timeout: 1), "Done should close the search bar")
    }

    /// The composer's quick-controls menu (Code-tab parity) carries the Brain
    /// and Effort pickers plus the big toggles — switching brains must never
    /// require opening Settings again.
    @MainActor
    func testChatControlsMenuHasBrainAndEffort() throws {
        let app = launchToChat()
        let controls = app.popUpButtons["chat.composer.controls"].firstMatch.exists
            ? app.popUpButtons["chat.composer.controls"].firstMatch
            : app.menuButtons["chat.composer.controls"].firstMatch
        XCTAssertTrue(controls.waitForExistence(timeout: 3), "Quick-controls menu should exist in the composer")
        controls.click()
        XCTAssertTrue(app.menuItems["Brain"].waitForExistence(timeout: 3)
                      || app.menuItems["Salehman"].exists,
                      "Controls menu must contain the Brain picker")
        XCTAssertTrue(app.menuItems["Effort"].exists
                      || app.menuItems["Instant"].exists
                      || app.menuItems["Balanced"].exists,
                      "Controls menu must contain the Effort picker")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// The composer's unified + menu carries BOTH sections (attachments and
    /// prompts) — the two-circles era must not regress back.
    @MainActor
    func testPlusMenuHasAttachAndPrompts() throws {
        let app = launchToChat()
        let plus = app.popUpButtons["chat.composer.plus"].firstMatch.exists
            ? app.popUpButtons["chat.composer.plus"].firstMatch
            : app.menuButtons["chat.composer.plus"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 3), "+ menu should exist in the composer")
        plus.click()
        XCTAssertTrue(app.menuItems["Attach file…"].waitForExistence(timeout: 3),
                      "+ menu must contain the attach actions")
        XCTAssertTrue(app.menuItems["Save current as prompt…"].exists,
                      "+ menu must contain the prompt actions")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testSlashMenuAppearsAndReturnPicksTopCommand() throws {
        let app = launchToChat()
        let field = app.textFields["chat.composer.field"]
        field.click()
        field.typeText("/su")
        field.typeKey(.return, modifierFlags: [])
        let value = field.value as? String ?? ""
        XCTAssertTrue(value.contains("Summarize our conversation"),
                      "↵ on /su should fill the summarize template, got: \(value)")

        field.typeKey("a", modifierFlags: .command)
        field.typeKey(.delete, modifierFlags: [])
    }

    /// Esc with a pending `/` query clears the composer (the onKeyPress handler
    /// calls `mission = ""` when chatSlashMatches is non-empty).
    @MainActor
    func testEscDismissesSlashMenu() throws {
        let app = launchToChat()
        let field = app.textFields["chat.composer.field"]
        field.click()
        field.typeText("/")

        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        field.typeKey(.escape, modifierFlags: [])

        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        let value = field.value as? String ?? ""
        XCTAssertTrue(value.isEmpty, "Esc with a pending slash query should clear the composer, got: '\(value)'")
    }

    /// The header clock opens the Conversations (history) sheet; Done closes
    /// it. Content-agnostic: archives may or may not exist on this machine.
    @MainActor
    func testHistorySheetOpensAndCloses() throws {
        let app = launchToChat()
        let clock = app.buttons["Conversation history"].firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 3), "Header should offer Conversation history")
        clock.click()
        XCTAssertTrue(app.staticTexts["Conversations"].waitForExistence(timeout: 3),
                      "History sheet should open with its title")
        app.buttons["Done"].firstMatch.click()
        XCTAssertFalse(app.staticTexts["Conversations"].waitForExistence(timeout: 1),
                       "Done should dismiss the history sheet")
    }

    @MainActor
    func testCaptureMenuIsAbsent() throws {
        let app = launchToChat()
        XCTAssertFalse(app.menuItems["Capture QA Snapshots"].exists)
    }
}
