import AppKit
import XCTest
import WordBarCore
@testable import WordBar

/// 在本进程的真实状态栏上分发右键事件，检查手动测验和退出操作。
final class ContextMenuTests: XCTestCase {
    /// 双语右键菜单应出现在空闲、学习英文和原位释义三种状态，保留原学习进度。
    @MainActor func testRightClickMenuInAllStatusItemStates() throws {
        let app = NSApplication.shared
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        try XCTSkipUnless(session?[kCGSessionOnConsoleKey as String] as? Bool == true && !NSScreen.screens.isEmpty,
                          "需要已登录的 macOS 桌面。")
        let policy = app.activationPolicy()
        _ = app.setActivationPolicy(.accessory)
        defer { _ = app.setActivationPolicy(policy) }
        app.finishLaunching()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LearningStore(directory: folder)
        let deck = WordDeck(id: "daily", name: "日常英语", words: [
            WordEntry(term: "egg", meaning: "蛋"), WordEntry(term: "rice", meaning: "米饭")
        ])
        let model = AppModel(store: store, builtIns: [deck])
        let host = WordBarDelegate()
        host.attach(model)
        let status = try XCTUnwrap(app.windows.compactMap { window in
            window.contentView.flatMap { self.button(in: $0, matching: { $0 is NSStatusBarButton && $0.target === host }) }
        }.first)
        let first = try self.openContextMenu(at: status)
        XCTAssertNotNil(first.item(withTitle: "退出词隙")?.action)
        XCTAssertNotNil(first.item(withTitle: "测验今日所学"))
        XCTAssertTrue(try XCTUnwrap(first.item(withTitle: "查看当前单词")).isHidden)

        var settings = model.preferences
        settings.language = .english
        model.update(settings)
        model.start()
        let second = try self.openContextMenu(at: status)
        XCTAssertFalse(try XCTUnwrap(second.item(withTitle: "Show Current Word")).isHidden)
        let quit = try XCTUnwrap(second.item(withTitle: "Quit WordBar"))
        XCTAssertTrue(quit.target === host)
        XCTAssertEqual(quit.keyEquivalent, "q")
        let manual = try XCTUnwrap(second.item(withTitle: "Quiz All Learned Words"))
        XCTAssertTrue(app.sendAction(try XCTUnwrap(manual.action), to: manual.target, from: manual))
        XCTAssertTrue(model.quizIsOpen)
        model.closeQuiz()
        model.revealInline()
        XCTAssertEqual(model.inlineWordID, "egg")
        let pause = try XCTUnwrap(second.item(withTitle: "Pause Round"))
        XCTAssertTrue(app.sendAction(try XCTUnwrap(pause.action), to: pause.target, from: pause))
        XCTAssertTrue(model.isRoundPaused)
        XCTAssertEqual(status.toolTip, "Round paused. Click to resume.")
        let pausedMenu = try self.openContextMenu(at: status)
        XCTAssertFalse(try XCTUnwrap(pausedMenu.item(withTitle: "Resume Round")).isHidden)
        try self.click(status, rightButton: false)
        XCTAssertFalse(model.isRoundPaused)
        XCTAssertEqual(status.title, "egg")
        model.revealInline()
        let good = try XCTUnwrap(self.button(in: status, matching: { $0.identifier?.rawValue == "inlineGood" }))
        good.performClick(nil)
        XCTAssertEqual(model.current?.id, "rice")
        let afterRating = try self.openContextMenu(at: status)
        let undo = try XCTUnwrap(afterRating.item(withTitle: "Undo Rating for “egg”"))
        XCTAssertFalse(undo.isHidden)
        XCTAssertTrue(app.sendAction(try XCTUnwrap(undo.action), to: undo.target, from: undo))
        XCTAssertEqual(status.title, "egg")
        XCTAssertEqual(model.completed, 0)
        model.revealInline()
        let check = try XCTUnwrap(self.button(in: status, matching: { $0.identifier?.rawValue == "inlineGood" }))
        let third = try self.openContextMenu(at: check)
        XCTAssertNotNil(third.item(withTitle: "Quit WordBar"))
        XCTAssertEqual(model.completed, 0)
        // 测试委托拦住终止请求，验证真正的「退出」命令，而不退出整套测试进程。
        let previousDelegate = app.delegate
        let termination = TerminationProbe()
        app.delegate = termination
        defer { app.delegate = previousDelegate }
        XCTAssertTrue(app.sendAction(try XCTUnwrap(quit.action), to: quit.target, from: quit))
        XCTAssertTrue(termination.requested)
        withExtendedLifetime(host) {}
    }

    /// 在自有视图树查找绑定的状态栏按钮或指定评分按钮。
    @MainActor private func button(in view: NSView, matching: (NSButton) -> Bool) -> NSButton? {
        if let button = view as? NSButton, matching(button) { return button }
        for child in view.subviews {
            if let button = self.button(in: child, matching: matching) { return button }
        }
        return nil
    }

    /// 打开菜单后立即取消跟踪，避免测试向其他应用发送操作。
    @MainActor private func openContextMenu(at button: NSButton, file: StaticString = #filePath, line: UInt = #line) throws -> NSMenu {
        let capture = MenuCapture()
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification,
                                                             object: nil, queue: nil) { notification in
            MainActor.assumeIsolated {
                guard let menu = notification.object as? NSMenu else { return }
                capture.menu = menu
                RunLoop.main.perform(inModes: [.eventTracking, .common]) { menu.cancelTrackingWithoutAnimation() }
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try self.click(button, rightButton: true)
        return try XCTUnwrap(capture.menu, "右键未显示菜单", file: file, line: line)
    }

    /// 在测试进程中发送一次完整单击。菜单可能同步消费抬起事件，剩余事件也须派发给窗口。
    @MainActor private func click(_ button: NSButton, rightButton: Bool) throws {
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        let window = try XCTUnwrap(button.window)
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        let down = try XCTUnwrap(NSEvent.mouseEvent(with: rightButton ? .rightMouseDown : .leftMouseDown,
            location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let up = try XCTUnwrap(NSEvent.mouseEvent(with: rightButton ? .rightMouseUp : .leftMouseUp,
            location: point, modifierFlags: [], timestamp: down.timestamp + 0.01,
            windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
        NSApp.postEvent(up, atStart: true)
        NSApp.postEvent(down, atStart: true)
        let posted = try XCTUnwrap(NSApp.nextEvent(matching: rightButton ? .rightMouseDown : .leftMouseDown,
            until: Date().addingTimeInterval(1), inMode: .default, dequeue: true))
        NSApp.sendEvent(posted)
        if let release = NSApp.nextEvent(matching: rightButton ? .rightMouseUp : .leftMouseUp,
                                         until: Date(), inMode: .default, dequeue: true) {
            NSApp.sendEvent(release)
        }
    }
}


/// 限制捕获的菜单引用只在 AppKit 主线程访问。
@MainActor
private final class MenuCapture {
    var menu: NSMenu?
}


/// 记录菜单项发出的系统退出请求，仅在测试中取消实际退出。
@MainActor
private final class TerminationProbe: NSObject, NSApplicationDelegate {
    var requested = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requested = true
        return .terminateCancel
    }
}
