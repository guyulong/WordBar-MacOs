import AppKit
import SwiftUI
import XCTest
import WordBarCore
@testable import WordBar

/// 在独立测试进程内通过 AppKit 控件操作真实弹层，学习记录只写临时目录。
final class MenuPanelTests: XCTestCase {
    /// 离屏装载真实测验控件，验证切换语言、原文展示、错误反馈和成绩页之间的点击流程。
    @MainActor func testQuizWindowChangesLanguageAndRevealsCorrectAnswer() throws {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        try XCTSkipUnless(session?[kCGSessionOnConsoleKey as String] as? Bool == true && !NSScreen.screens.isEmpty,
                          "此测试需要已登录的 macOS 桌面。")
        _ = NSApplication.shared
        var appWindows: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &appWindows)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LearningStore(directory: folder)
        let deck = WordDeck(id: "daily", name: "日常英语", words: [
            WordEntry(term: "glimpse", meaning: "一瞥"), WordEntry(term: "solid", meaning: "牢固的"),
            WordEntry(term: "honest", meaning: "诚实的"), WordEntry(term: "patient", meaning: "耐心的")
        ])
        let model = AppModel(store: store, builtIns: [deck])
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: QuizView.contentSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: QuizView(model: model))
        window.display()
        model.startQuiz(.today)
        XCTAssertNotNil(try self.control(named: "暂无可测验的词", within: window))
        var preferences = model.preferences
        preferences.language = .english
        preferences.roundSize = 1
        model.update(preferences)
        XCTAssertNotNil(try self.control(named: "No quiz questions yet", within: window))

        try store.record(.good, for: deck.words[0], now: Date())
        try store.record(.good, for: deck.words[1], now: Date())
        model.startQuiz(.history)
        let question = try XCTUnwrap(model.quizQuestions.first)
        XCTAssertEqual(model.quizQuestions.count, 1)
        XCTAssertNotNil(try self.control(named: question.asksForWord ? question.word.meaning : question.word.term, within: window))
        let wrong = try XCTUnwrap(question.choices.indices.first { $0 != question.correctIndex })
        let option = try self.control(named: "quizOption\(wrong)", within: window)
        XCTAssertTrue(option.accessibilityPerformPress?() == true)
        XCTAssertEqual(model.quizSelection, wrong)
        XCTAssertEqual(model.quizIndex, 0)
        XCTAssertNotNil(try self.control(named: "Incorrect. The answer is option \(question.correctIndex + 1).", within: window))
        let next = try self.control(named: "quizNext", within: window)
        XCTAssertTrue(next.accessibilityPerformPress?() == true)
        XCTAssertNotNil(try self.control(named: "Quiz complete", within: window))
        XCTAssertEqual(model.quizCorrectCount, 0)
        let done = try self.control(named: "quizDone", within: window)
        XCTAssertTrue(done.accessibilityPerformPress?() == true)
        XCTAssertFalse(model.quizIsOpen)
    }

    /// 两档原位评分、点释义展开、关闭原位模式及四档快捷键经过真实菜单栏控件。
    @MainActor func testStatusItemOpensPanelAndRatesWords() throws {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        try XCTSkipUnless(session?[kCGSessionOnConsoleKey as String] as? Bool == true && !NSScreen.screens.isEmpty,
                          "此测试需要已登录的 macOS 桌面。")
        let app = NSApplication.shared
        let policy = app.activationPolicy()
        _ = app.setActivationPolicy(.accessory)
        defer { _ = app.setActivationPolicy(policy) }
        app.finishLaunching()
        // 请求本进程的辅助功能对象，让 SwiftUI 按需要创建面板的辅助功能树。
        var appWindows: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &appWindows)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let deck = WordDeck(id: "daily", name: "日常英语", words: [
            WordEntry(term: "glimpse", meaning: "一瞥"),
            WordEntry(term: "steady", meaning: "稳定的"),
            WordEntry(term: "narrow", meaning: "狭窄的"),
            WordEntry(term: "patient", meaning: "耐心的")
        ])
        let model = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        let host = WordBarDelegate()
        host.attach(model)
        let button = try XCTUnwrap(app.windows.compactMap { window -> NSStatusBarButton? in
            guard let view = window.contentView else { return nil }
            return self.statusButton(in: view, target: host)
        }.first, "未找到已绑定的菜单栏按钮")
        self.flushUI()
        XCTAssertEqual(button.title, "")
        XCTAssertNotNil(button.image)

        button.performClick(nil)
        let start = try self.control(named: "startRound")
        XCTAssertTrue(start.accessibilityPerformPress?() == true)
        self.flushUI()
        XCTAssertEqual(button.title, "glimpse")
        XCTAssertNil(button.image)
        XCTAssertFalse(self.hasOpenPopover)

        button.performClick(nil)
        self.flushUI()
        XCTAssertFalse(self.hasOpenPopover)
        XCTAssertEqual(model.inlineWordID, "glimpse")
        let meaning = try self.inlineButton("inlineMeaning", near: button)
        XCTAssertTrue(meaning.title.contains("一瞥"))
        try self.clickAtCenter(of: meaning)
        XCTAssertNotNil(try self.control(named: "一瞥"))
        XCTAssertNotNil(try self.control(named: "朗读美式英语"))
        XCTAssertNotNil(try self.control(named: "朗读英式英语"))
        try self.pressKey("\u{F703}", code: 124)
        XCTAssertEqual(button.title, "steady")
        XCTAssertEqual(model.completed, 0)
        XCTAssertFalse(self.hasOpenPopover)

        button.performClick(nil)
        self.flushUI()
        let good = try self.inlineButton("inlineGood", near: button)
        try self.clickAtCenter(of: good)
        XCTAssertEqual(button.title, "narrow")
        XCTAssertEqual(model.completed, 1)
        XCTAssertFalse(self.hasOpenPopover)
        // 上一个词的原位按钮已经撤下，迟到的重复动作不能给当前词记分。
        good.performClick(nil)
        XCTAssertEqual(model.completed, 1)
        XCTAssertNil(model.inlineWordID)

        button.performClick(nil)
        self.flushUI()
        let again = try self.inlineButton("inlineAgain", near: button)
        try self.clickAtCenter(of: again)
        XCTAssertEqual(button.title, "patient")
        XCTAssertEqual(model.completed, 2)
        XCTAssertFalse(self.hasOpenPopover)

        var settings = model.preferences
        settings.inlineMeaning = false
        model.update(settings)
        button.performClick(nil)
        XCTAssertNotNil(try self.control(named: "耐心的"))
        XCTAssertNil(model.inlineWordID)
        try self.pressKey("2", code: 19)
        XCTAssertEqual(button.title, "glimpse")
        XCTAssertEqual(model.completed, 3)
        XCTAssertFalse(self.hasOpenPopover)

        settings.inlineMeaning = true
        settings.fourGrades = true
        model.update(settings)
        button.performClick(nil)
        XCTAssertNotNil(try self.control(named: "简单"))
        XCTAssertNil(model.inlineWordID)
        try self.pressKey("4", code: 21)
        XCTAssertEqual(button.title, "")
        XCTAssertNotNil(button.image)
        XCTAssertFalse(self.hasOpenPopover)
        let restored = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        XCTAssertEqual(restored.counts.new, 0)
        withExtendedLifetime(host) {}
    }

    /// 从宿主的窗口树查找连接到这个委托的菜单栏按钮，避免访问用户的其他应用。
    @MainActor private func statusButton(in view: NSView, target: WordBarDelegate) -> NSStatusBarButton? {
        if let button = view as? NSStatusBarButton, button.target === target { return button }
        for child in view.subviews {
            if let button = self.statusButton(in: child, target: target) { return button }
        }
        return nil
    }

    /// 按对外提供的辅助功能标识查找同一状态栏窗口中当前可见的原生按钮。
    @MainActor private func inlineButton(_ id: String, near status: NSStatusBarButton) throws -> NSButton {
        let root = try XCTUnwrap(status.window?.contentView)
        root.layoutSubtreeIfNeeded()
        var pending = [root]
        while let view = pending.popLast() {
            if let button = view as? NSButton, button.accessibilityIdentifier() == id,
               !button.isHiddenOrHasHiddenAncestor {
                return button
            }
            pending.append(contentsOf: view.subviews)
        }
        return try XCTUnwrap(nil, "没有找到原位控件「\(id)」")
    }

    /// 在控件中心验证命中视图，并把鼠标事件发给本进程的窗口，不移动桌面上的鼠标指针。
    @MainActor private func clickAtCenter(of button: NSButton) throws {
        let window = try XCTUnwrap(button.window)
        let content = try XCTUnwrap(window.contentView)
        let center = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
        let windowPoint = button.convert(center, to: nil)
        let hitPoint = content.superview?.convert(center, from: button) ?? windowPoint
        let hit = try XCTUnwrap(content.hitTest(hitPoint), "原位按钮中心没有命中视图")
        XCTAssertTrue(hit === button || hit.isDescendant(of: button),
                      "菜单栏宿主截获了原位控件的点击：\(hit)")
        let timestamp = ProcessInfo.processInfo.systemUptime
        let down = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: windowPoint, modifierFlags: [], timestamp: timestamp,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let up = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseUp, location: windowPoint, modifierFlags: [], timestamp: timestamp + 0.01,
            windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
        // NSButton 在按下时同步等待抬起事件，先投到本进程队列，再交给窗口分发按下。
        NSApp.postEvent(up, atStart: true)
        window.sendEvent(down)
        self.flushUI()
    }

    /// 弹层由菜单栏按钮在本进程显示，忽略无关的窗口与已关闭的界面。
    @MainActor private var hasOpenPopover: Bool {
        NSApp.windows.contains { $0.isVisible && $0.accessibilityRole() == .popover }
    }

    /// 直接分发到测试进程的当前弹层，实现数字评分与方向键的真实响应验证。
    @MainActor private func pressKey(_ characters: String, code: UInt16) throws {
        let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.accessibilityRole() == .popover })
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        NSApp.sendEvent(event)
        self.flushUI()
    }

    /// 读取本进程的辅助功能树，不会向系统投递按键或打开跨进程权限。
    @MainActor private func control(named name: String, within window: NSWindow? = nil) throws -> AnyObject {
        let deadline = Date().addingTimeInterval(2)
        repeat {
            self.flushUI()
            let windows: [NSWindow]
            if let window {
                windows = [window]
            } else {
                windows = NSApp.windows.filter { $0.isVisible && $0.accessibilityRole() == .popover }
            }
            var pending: [Any] = windows.compactMap(\.contentView)
            var seen = Set<ObjectIdentifier>()
            while let candidate = pending.popLast() {
                let item = candidate as AnyObject
                guard seen.insert(ObjectIdentifier(item)).inserted else { continue }
                var value: String?
                if item.accessibilityRole?() == .staticText {
                    value = item.accessibilityValue?()
                }
                if item.accessibilityIdentifier?() == name || item.accessibilityLabel?() == name
                    || item.accessibilityTitle?() == name || value == name {
                    return item
                }
                pending.append(contentsOf: item.accessibilityChildren?() ?? [])
            }
        } while Date() < deadline
        return try XCTUnwrap(nil, "没有找到面板控件「\(name)」")
    }

    /// 推进当前进程的主循环，等待 SwiftUI 将按钮动作同步到状态栏和浮层。
    @MainActor private func flushUI() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
    }
}
