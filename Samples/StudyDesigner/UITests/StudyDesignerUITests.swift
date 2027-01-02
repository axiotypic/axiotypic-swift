import XCTest

@MainActor
final class StudyDesignerUITests: XCTestCase {
    private func press(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        #if os(macOS)
            element.click()
        #else
            element.tap()
        #endif
    }

    func testBuildAnUnfinishedGraph() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        press(app.buttons["planFromGraph"])
        func newGraph() {
            press(app.buttons["graphFile"])
            #if os(macOS)
                press(app.menuItems["New graph"])
            #else
                press(app.buttons["New graph"])
            #endif
        }
        newGraph()
        XCTAssertFalse(app.buttons["transferStudy"].isEnabled)
        for name in ["Tutoring", "Score"] {
            press(app.buttons["addVariable"])
            if name == "Tutoring" {
                press(app.buttons["applyGraphEdit"])
                XCTAssertTrue(app.staticTexts["Enter a name for the variable."].waitForExistence(timeout: 5))
                press(app.buttons["OK"])
            }
            let field = app.textFields["variableName"]
            press(field)
            field.typeText(name)
            press(app.buttons["applyGraphEdit"])
        }
        press(app.buttons["addArrow"])
        press(app.buttons["applyGraphEdit"])
        XCTAssertTrue(app.buttons["arrow-0-1"].waitForExistence(timeout: 10))
        press(app.buttons["undoGraph"])
        XCTAssertTrue(app.buttons["arrow-0-1"].waitForNonExistence(timeout: 5))
        press(app.buttons["redoGraph"])
        XCTAssertTrue(app.buttons["arrow-0-1"].waitForExistence(timeout: 5))
        press(app.buttons["arrow-0-1"])
        press(app.buttons["reverseArrow"])
        press(app.buttons["applyGraphEdit"])
        XCTAssertTrue(app.buttons["arrow-1-0"].waitForExistence(timeout: 5))
        press(app.buttons["undoGraph"])
        newGraph()
        press(app.buttons["Cancel"])
        capture(app.windows.firstMatch, name: "Edit graph")
        press(app.buttons["closeGraph"])
        press(app.buttons["planFromGraph"])
        press(app.buttons["Edit"])
        XCTAssertTrue(app.buttons["arrow-0-1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["transferStudy"].isEnabled)
        #if os(iOS)
            press(app.buttons["saveGraph"])
            XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 10))
        #endif
    }

    func testEditTheDrawing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        press(app.buttons["planFromGraph"])
        press(app.buttons["Graph"])
        let distance = app.buttons["box-2"]
        let practice = app.buttons["box-4"]
        XCTAssertTrue(distance.waitForExistence(timeout: 10))
        let origin = distance.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        func drag(_ start: XCUICoordinate, _ end: XCUICoordinate) {
            #if os(macOS)
                start.click(forDuration: 0.2, thenDragTo: end)
            #else
                start.press(forDuration: 0.2, thenDragTo: end)
            #endif
        }
        let top = distance.frame.midY
        drag(origin, origin.withOffset(CGVector(dx: 0, dy: 42)))
        XCTAssertGreaterThan(distance.frame.midY, top + 20)
        press(app.buttons["undoGraph"])
        XCTAssertEqual(distance.frame.midY, top, accuracy: 2)
        let edge = distance.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        drag(edge, practice.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        let effect = app.buttons["effect-2-4"]
        XCTAssertTrue(effect.waitForExistence(timeout: 5))
        capture(app.windows.firstMatch, name: "New arrow on the graph")
        press(app.buttons["undoGraph"])
        XCTAssertTrue(effect.waitForNonExistence(timeout: 5))
        press(app.buttons["redoGraph"])
        XCTAssertTrue(effect.waitForExistence(timeout: 5))
        press(app.buttons["undoGraph"])

        let direct = app.buttons["effect-3-5"]
        press(direct)
        let tail = app.buttons["box-3"].coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5))
        drag(tail, distance.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(app.buttons["effect-2-5"].waitForExistence(timeout: 5))
        XCTAssertFalse(direct.exists)
        press(app.buttons["undoGraph"])
        let head = app.buttons["box-5"].coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        drag(head, app.buttons["box-1"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(app.buttons["effect-3-1"].waitForExistence(timeout: 5))
        XCTAssertFalse(direct.exists)
    }

    func testGraphKeyboard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        press(app.buttons["planFromGraph"])
        press(app.buttons["Graph"])
        let distance = app.buttons["box-2"]
        press(distance)
        let y = distance.frame.midY
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(distance.isSelected)
        XCTAssertGreaterThan(distance.frame.midY, y + 3)
        app.typeKey(.tab, modifierFlags: [])
        XCTAssertTrue(app.buttons["box-3"].wait(for: \.isSelected, toEqual: true, timeout: 4))
        app.typeKey(.tab, modifierFlags: .shift)
        XCTAssertTrue(distance.wait(for: \.isSelected, toEqual: true, timeout: 4))
        // Undo restores the selection that was active when the move began.
        // The next key must act on that box, even if Tab moved focus elsewhere.
        app.typeKey(.tab, modifierFlags: [])
        XCTAssertTrue(app.buttons["box-3"].wait(for: \.isSelected, toEqual: true, timeout: 4))
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(distance.wait(for: \.isSelected, toEqual: true, timeout: 4))
        XCTAssertEqual(distance.frame.midY, y, accuracy: 2)
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertGreaterThan(distance.frame.midY, y + 3)
        let effect = app.buttons["effect-3-5"]
        press(effect)
        XCTAssertTrue(effect.wait(for: \.isSelected, toEqual: true, timeout: 4))
        #if os(iOS)
            app.typeKey("d", modifierFlags: [])
        #else
            app.typeKey(.delete, modifierFlags: [])
        #endif
        XCTAssertTrue(effect.waitForNonExistence(timeout: 5))
        XCTAssertTrue(distance.exists)
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(effect.waitForExistence(timeout: 5))
    }

    func testFrontDoorThroughPractice() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        press(app.buttons["planFromGraph"])
        let transfer = app.buttons["transferStudy"]
        XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        // Leave Practice as the only path from tutoring to score.
        press(app.buttons["Graph"])
        press(app.buttons["effect-3-5"])
        press(app.buttons["removeSelection"])
        press(app.buttons["Study"])
        #if os(iOS)
            func reveal(_ element: XCUIElement) {
                for _ in 0..<4 {
                    if element.exists && element.isHittable { return }
                    app.swipeUp()
                }
                XCTAssertTrue(element.isHittable)
            }
            let disclosure = app.buttons["Measured variables"]
            reveal(disclosure)
            press(disclosure)
            let grade = app.switches["measured-0"].firstMatch
            reveal(grade)
            grade.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                .withOffset(CGVector(dx: -36, dy: 0)).tap()
            XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: false, timeout: 5))
        #else
            press(app.disclosureTriangles["Measured variables"])
            press(app.checkBoxes["measured-0"])
        #endif
        press(app.buttons["Compare"])
        let estimate = app.staticTexts["frontDoorEstimate"]
        XCTAssertTrue(estimate.waitForExistence(timeout: 10))
        XCTAssertTrue(estimate.label.contains("0.08"))
        XCTAssertFalse(transfer.isEnabled)
        capture(app.windows.firstMatch, name: "Front-door analysis through practice")

        // The structure still permits this analysis, but no data can have these effects.
        press(app.buttons["Graph"])
        press(app.buttons["effect-3-4"])
        press(app.buttons["editSelection"])
        let effect = app.textFields["arrowEffect"]
        press(effect)
        effect.typeKey("a", modifierFlags: .command)
        effect.typeText("1")
        press(app.buttons["applyGraphEdit"])
        press(app.buttons["Compare"])
        let warning = app.staticTexts["effectWarning"]
        XCTAssertTrue(warning.waitForExistence(timeout: 10))
        XCTAssertTrue(warning.label.contains("Practice"))
        XCTAssertFalse(estimate.exists)
        XCTAssertFalse(transfer.isEnabled)
    }

    func testCompareTutoring() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        press(app.buttons["planFromGraph"])
        let transfer = app.buttons["transferStudy"]
        XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        press(app.buttons["Compare"])
        press(app.buttons["choice-none"])
        XCTAssertFalse(transfer.isEnabled)
        press(app.buttons["Graph"])
        XCTAssertTrue(app.staticTexts["Causal graph"].waitForExistence(timeout: 10))
        capture(app.windows.firstMatch, name: "Prior grade affects tutoring and score")
        XCTAssertTrue(app.staticTexts["graphExplanation"].waitForExistence(timeout: 10))
        #if os(iOS)
            if !app.buttons["fix-0"].isHittable { app.swipeUp() }
        #endif
        press(app.buttons["fix-0"])
        XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        press(app.buttons["Compare"])
        XCTAssertTrue(app.buttons["choice-0"].label.contains("178"))
        press(app.buttons["choice-0-1"])
        XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: true, timeout: 30))
    }

    func testInvalidSizeBlocksTransfer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        press(app.buttons["planFromGraph"])
        let transfer = app.buttons["transferStudy"]
        XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        let people = app.textFields["graphPeople"]
        press(people)
        // Exceed 100,000 whether the field selects the current size or places the cursor.
        people.typeText("999999")
        XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: false, timeout: 5))
        people.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: true, timeout: 30))
    }

    func testPlanFromTutoring() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let open = app.buttons["planFromGraph"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        #if os(macOS)
            open.click()
        #else
            open.tap()
        #endif
        let transfer = app.buttons["transferStudy"]
        XCTAssertTrue(transfer.waitForExistence(timeout: 10))
        XCTAssertTrue(transfer.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        #if os(macOS)
            transfer.click()
        #else
            transfer.tap()
        #endif
        XCTAssertTrue(app.buttons["showCode"].wait(for: \.isEnabled, toEqual: true, timeout: 60))
        XCTAssertEqual(app.textFields["size"].value as? String, "150")
        XCTAssertEqual(app.textFields["gain"].value as? String, "2.0")
        for design in ["Paired measurements", "Regression"] {
            #if os(macOS)
                press(app.popUpButtons["design"])
                press(app.menuItems[design])
            #else
                press(app.buttons["design"])
                press(app.buttons[design])
            #endif
            XCTAssertEqual(app.textFields["size"].value as? String, "150")
            XCTAssertEqual(app.textFields["gain"].value as? String, "2.0")
        }
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'in Score' AND label CONTAINS 'Tutoring'"))
                .firstMatch.waitForExistence(timeout: 5))
    }

    func testEnterGainAndInspectCode() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let field = app.textFields["gain"]
        let code = app.buttons["showCode"]
        let report = app.descendants(matching: .any).matching(identifier: "copyReport").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertEqual(field.label, "Expected gain")
        XCTAssertTrue(report.exists)
        XCTAssertFalse(report.isEnabled)
        XCTAssertFalse(code.isEnabled)
        #if os(macOS)
            field.click()
        #else
            field.tap()
        #endif
        field.typeText("5")
        #if os(macOS)
            field.typeKey(.tab, modifierFlags: [])
        #else
            if app.buttons["Done"].isHittable { app.buttons["Done"].tap() }
        #endif
        XCTAssertTrue(code.wait(for: \.isEnabled, toEqual: true, timeout: 60))
        XCTAssertTrue(report.isEnabled)
        let window = app.windows.firstMatch
        capture(window, name: "Study plan")
        let audits: XCUIAccessibilityAuditType = [.sufficientElementDescription, .elementDetection]
        #if os(macOS)
            // AppKit exposes a disabled group the size of the whole window.
            // Audit its contents, including the scroll areas and their labels.
            let frame = window.frame
            try app.performAccessibilityAudit(for: audits) { issue in
                guard let element = issue.element else { return false }
                return issue.auditType == .sufficientElementDescription && element.elementType == .group
                    && !element.isEnabled && element.frame == frame
            }
            let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
                .withOffset(CGVector(dx: -3, dy: -3))
            let width = window.frame.width
            let delta = width >= 860 ? 640 - width : 960 - width
            corner.click(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: delta, dy: 0)))
            XCTAssertNotEqual(width, window.frame.width)
            capture(window, name: "Resized plan")
            XCTAssertTrue(field.exists)
            code.click()
        #else
            try app.performAccessibilityAudit(for: audits)
            app.swipeUp()
            capture(window, name: "Results")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
            XCTAssertTrue(code.isHittable)
            capture(window, name: "Landscape plan")
            code.tap()
        #endif
        XCTAssertTrue(app.buttons["Copy code"].waitForExistence(timeout: 5))
    }

    #if compiler(>=6.4)
        func testVoiceOverReadsGain() async throws {
            guard #available(iOS 27, macOS 27, *) else {
                throw XCTSkip("VoiceOver automation requires iOS 27 or macOS 27.")
            }
            let voice = XCUIDevice.shared.voiceOverService
            let enabled = voice.isEnabled
            defer { if !enabled && voice.isEnabled { try? voice.disable() } }
            if !enabled {
                do {
                    try voice.enable()
                } catch {
                    throw XCTSkip("VoiceOver could not start on this destination. \(error.localizedDescription)")
                }
            }
            let app = XCUIApplication()
            app.launch()
            let field = app.textFields["gain"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            #if os(macOS)
                field.click()
            #else
                field.tap()
            #endif
            // Focus changes before VoiceOver finishes preparing the announcement.
            for _ in 0..<20 {
                if let speech = try? voice.currentSpeech(), speech.utterance.contains("Expected gain") { return }
                try await Task.sleep(for: .milliseconds(150))
            }
            let last = try voice.currentSpeech()
            XCTFail("Expected gain field announcement missing. Heard \(last.utterance)")
        }
    #endif

    private func capture(_ window: XCUIElement, name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
