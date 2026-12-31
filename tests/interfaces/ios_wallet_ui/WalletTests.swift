// Apple UI test bundle only. No XCTest code or fixtures are linked into KChat.
import XCTest

@MainActor
final class WalletTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.kenselabs.kchat")
    private let phrase = "TEST_WALLET_PHRASE"

    private func attach() {
        continueAfterFailure = false
        // The harness substitutes the ID of the simulator it just created.
        XCTAssertEqual(ProcessInfo.processInfo.environment["SIMULATOR_UDID"], "TEST_SIMULATOR_ID")
        if app.state != .runningForeground { app.activate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12))
    }

    private func element(_ name: String) -> XCUIElement {
        let prefix = NSPredicate(format: "identifier BEGINSWITH %@", name + "_")
        return app.descendants(matching: .any).matching(prefix).firstMatch
    }

    private func tap(_ name: String) {
        let control = element(name)
        XCTAssertTrue(control.waitForExistence(timeout: 10), name)
        control.tap()
    }

    private func enter(_ name: String, _ text: String) {
        tap(name)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        // Tapping each key exercises the real keyboard and the hidden editor.
        for letter in text {
            let key = NSPredicate(format: "label ==[c] %@", String(letter))
            app.keyboards.keys.matching(key).firstMatch.tap()
        }
    }

    private func checkSignedIn() {
        XCTAssertTrue(element("tab_me").waitForExistence(timeout: 15))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    }

    private func signOut() {
        tap("tab_me")
        let logout = element("btn_logout")
        for _ in 0..<4 {
            if logout.exists && logout.isHittable { break }
            app.swipeUp()
        }
        tap("btn_logout")
        tap("confirm")
        XCTAssertTrue(element("auth_kchat_wallet").waitForExistence(timeout: 12))
    }

    private func unlock() {
        enter("wallet_password", phrase)
        tap("auth_kchat_wallet")
        checkSignedIn()
    }

    func testCreation() {
        attach()
        tap("auth_kchat_wallet")
        enter("wallet_password", "ww")
        app.keyboards.keys["delete"].tap()
        app.keyboards.keys["delete"].tap()
        enter("wallet_password", phrase)
        enter("wallet_confirm", phrase)
        tap("auth_kchat_wallet")
        checkSignedIn()
    }

    func testRecovery() {
        attach()
        checkSignedIn()
        signOut()
    }

    private func saveLocally(prefix: String) {
        let labels = NSPredicate(format: "label IN %@", ["保存到“文件”", "Save to Files"])
        let save = app.cells.matching(labels).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 12))
        save.tap()
        let action = app.buttons["DOCPicker.actionButton"]
        XCTAssertTrue(action.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["我的iPhone"].exists || app.staticTexts["On My iPhone"].exists)
        let name = app.textFields["DOCPicker.filenameTextField"].value as? String ?? ""
        XCTAssertTrue(name.hasPrefix(prefix))
        action.tap()
        XCTAssertTrue(action.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.cells["actionGroupCell"].waitForNonExistence(timeout: 15))
    }

    func testExport() {
        attach()
        tap("auth_kchat_wallet")
        tap("wallet_export")
        saveLocally(prefix: "kchat-wallet-")
        unlock()
        signOut()
    }

    func testMissingPackage() {
        attach()
        checkSignedIn()
        tap("tab_me")
        let labels = NSPredicate(format: "label IN %@", ["关于 KChat", "About KChat"])
        let about = app.buttons.matching(labels).firstMatch
        for _ in 0..<4 {
            if about.exists && about.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(about.waitForExistence(timeout: 8))
        about.tap()
        XCTAssertTrue(element("upd_check").waitForExistence(timeout: 12))
        XCTAssertFalse(element("upd_download").waitForExistence(timeout: 2))
        XCTAssertFalse(element("upd_install").exists)
    }

    func testRejectPackage() {
        attach()
        tap("upd_check")
        tap("upd_download")
        XCTAssertTrue(element("upd_check").waitForExistence(timeout: 30))
        XCTAssertFalse(element("upd_install").exists)
    }

    func testDownloadPackage() {
        attach()
        tap("upd_check")
        tap("upd_download")
        XCTAssertTrue(element("upd_install").waitForExistence(timeout: 30))
    }

    func testExportPackage() {
        attach()
        tap("upd_recheck")
        tap("upd_download")
        tap("upd_install")
        saveLocally(prefix: "KChat-v")
        tap("upd_close")
    }

    func testAfterReplacement() {
        attach()
        checkSignedIn()
        signOut()
        tap("auth_kchat_wallet")
        unlock()
        signOut()
    }

    func testPick() {
        attach()
        tap("wallet_import")
        let labels = NSPredicate(format: "label IN %@", ["取消", "Cancel"])
        let cancel = app.buttons.matching(labels).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 12))
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 12))
        // Dismissal can still cover the import button after Cancel vanishes.
        let importButton = element("wallet_import")
        XCTAssertTrue(importButton.wait(for: \.isHittable, toEqual: true, timeout: 10))
        tap("wallet_import")
        XCTAssertTrue(cancel.waitForExistence(timeout: 12))
        let name = NSPredicate(format: "identifier BEGINSWITH %@ AND identifier CONTAINS %@", "kchat-wallet-", ".kcb")
        let files = app.cells.matching(name)
        let item = files.firstMatch
        // Recents may not have indexed the file yet. Browse the local folder.
        if !item.waitForExistence(timeout: 5) {
            let browse = NSPredicate(format: "label IN %@", ["浏览", "Browse"])
            let tab = app.buttons.matching(browse).firstMatch
            if tab.exists && tab.isHittable { tab.tap() }
            let local = NSPredicate(format: "label IN %@", ["我的iPhone", "On My iPhone"])
            let location = app.cells.matching(local).firstMatch
            if location.waitForExistence(timeout: 4) && location.isHittable { location.tap() }
        }
        XCTAssertTrue(item.waitForExistence(timeout: 15))
        XCTAssertEqual(files.count, 1)
        XCTAssertTrue(item.label.contains("148"))
        item.tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 8))
        enter("wallet_password", phrase + "w")
        tap("auth_kchat_wallet")
        XCTAssertFalse(element("tab_me").waitForExistence(timeout: 3))
        XCTAssertTrue(element("wallet_password").exists)
        XCTAssertFalse(element("wallet_export").exists)
    }

    func testUnlock() {
        attach()
        enter("wallet_password", phrase)
        tap("auth_kchat_wallet")
        XCTAssertTrue(element("wallet_export").waitForExistence(timeout: 12))
        unlock()
        signOut()
    }
}
