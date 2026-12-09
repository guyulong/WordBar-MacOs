import AppKit
import SwiftUI
import XCTest
import WordBarCore
@testable import WordBar

/// 在独立测试进程内通过 AppKit 控件操作真实弹层，学习记录只写临时目录。
final class MenuPanelTests: XCTestCase {
    /// 冷启动后通过真实菜单栏打开续学面板，分别操作继续和结束，核对两种语言及剩余词数。
    @MainActor func testColdLaunchOffersResumeOrEndInPanel() throws {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        try XCTSkipUnless(session?[kCGSessionOnConsoleKey as String] as? Bool == true && !NSScreen.screens.isEmpty,
                          "此测试需要已登录的 macOS 桌面。")
        let app = NSApplication.shared
        let policy = app.activationPolicy()
        _ = app.setActivationPolicy(.accessory)
        defer { _ = app.setActivationPolicy(policy) }
        app.finishLaunching()
        var windows: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &windows)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let deck = WordDeck(id: "daily", name: "日常", words: [WordEntry(term: "one", meaning: "一"), WordEntry(term: "two", meaning: "二")])
        let original = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        original.start()
        original.revealInline()
        original.rate(.good, wordID: "one")
        for language in [AppLanguage.chinese, .english] {
            let model = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
            var prefs = model.preferences
            prefs.language = language
            model.update(prefs)
            let host = WordBarDelegate()
            host.attach(model)
            self.flushUI()
            let button = try XCTUnwrap(app.windows.compactMap { window in
                window.contentView.flatMap { self.statusButton(in: $0, target: host) }
            }.first)
            XCTAssertEqual(button.title, "")
            XCTAssertNotNil(button.image)
            XCTAssertTrue(model.hasSavedRound)
            try self.clickAtCenter(of: button)
            XCTAssertTrue(self.hasOpenPopover)
            XCTAssertNotNil(try self.control(named: language.text("已评 1 / 2 词", "1 of 2 words rated")))
            let action = try self.control(named: language == .chinese ? "resumeSavedRound" : "endSavedRound")
            XCTAssertTrue(action.accessibilityPerformPress?() == true)
            self.flushUI()
            if language == .chinese {
                XCTAssertEqual(button.title, "two")
                XCTAssertFalse(self.hasOpenPopover)
            } else {
                XCTAssertNotNil(try self.control(named: "startRound"))
                XCTAssertEqual(model.counts.new, 1)
                XCTAssertNil(try LearningStore(directory: folder).unfinishedRound())
                button.performClick(nil)
            }
            withExtendedLifetime(host) {}
        }
    }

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
        XCTAssertNotNil(try self.control(named: question.word.term, within: window))
        let retry = try self.control(named: "quizRetry", within: window)
        XCTAssertTrue(retry.accessibilityPerformPress?() == true)
        let retried = try XCTUnwrap(model.quizQuestions.first)
        XCTAssertEqual(retried.word, question.word)
        XCTAssertEqual(model.quizQuestions.count, 1)
        XCTAssertNotNil(try self.control(named: "quizOption0", within: window))
        let digit = String(retried.correctIndex + 1)
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, characters: digit, charactersIgnoringModifiers: digit,
                                                isARepeat: false, keyCode: [18, 19, 20, 21][retried.correctIndex]))
        XCTAssertTrue(window.performKeyEquivalent(with: key))
        XCTAssertEqual(model.quizCorrectCount, 1)
        let finish = try self.control(named: "quizNext", within: window)
        XCTAssertTrue(finish.accessibilityPerformPress?() == true)
        let done = try self.control(named: "quizDone", within: window)
        XCTAssertTrue(done.accessibilityPerformPress?() == true)
        XCTAssertFalse(model.quizIsOpen)
    }

    /// 通过真实菜单栏控件验证原位评分、卡片快捷键以及轮后继续或结束。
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
            WordEntry(term: "patient", meaning: "耐心的"),
            WordEntry(term: "bright", meaning: "明亮的")
        ])
        let model = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        var settings = model.preferences
        settings.roundSize = 4
        model.update(settings)
        let host = WordBarDelegate()
        host.attach(model)
        let button = try XCTUnwrap(app.windows.compactMap { window -> NSStatusBarButton? in
            guard let view = window.contentView else { return nil }
            return self.statusButton(in: view, target: host)
        }.first, "未找到已绑定的菜单栏按钮")
        self.flushUI()
        XCTAssertEqual(button.title, "")
        XCTAssertNotNil(button.image)
        // 系统菜单栏按按钮的宿主尺寸显示图像，仅检查 image 非空无法发现边缘被裁切。
        let idleIconSize = try XCTUnwrap(button.superview).bounds.size

        button.performClick(nil)
        let start = try self.control(named: "startRound")
        XCTAssertTrue(start.accessibilityPerformPress?() == true)
        self.flushUI()
        XCTAssertEqual(button.accessibilityLabel(), "glimpse")
        XCTAssertFalse(self.hasOpenPopover)

        button.performClick(nil)
        self.flushUI()
        XCTAssertFalse(self.hasOpenPopover)
        XCTAssertEqual(model.inlineWordID, "glimpse")
        let meaning = try self.menuText("inlineMeaning", near: button)
        XCTAssertTrue(meaning.title.contains("一瞥"))
        try self.clickAtCenter(of: meaning)
        XCTAssertNotNil(try self.control(named: "一瞥"))
        XCTAssertNotNil(try self.control(named: "朗读美式英语"))
        XCTAssertNotNil(try self.control(named: "朗读英式英语"))
        try self.pressKey("\u{F703}", code: 124)
        XCTAssertEqual(button.accessibilityLabel(), "steady")
        XCTAssertEqual(model.completed, 0)
        XCTAssertFalse(self.hasOpenPopover)

        button.performClick(nil)
        self.flushUI()
        let good = try self.inlineButton("inlineGood", near: button)
        try self.clickAtCenter(of: good)
        XCTAssertEqual(button.accessibilityLabel(), "narrow")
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
        XCTAssertEqual(button.accessibilityLabel(), "patient")
        XCTAssertEqual(model.completed, 2)
        XCTAssertFalse(self.hasOpenPopover)

        settings.inlineMeaning = false
        model.update(settings)
        button.performClick(nil)
        XCTAssertNotNil(try self.control(named: "耐心的"))
        XCTAssertNil(model.inlineWordID)
        try self.pressKey("2", code: 19)
        XCTAssertEqual(button.accessibilityLabel(), "glimpse")
        XCTAssertEqual(model.completed, 3)
        XCTAssertFalse(self.hasOpenPopover)

        settings.inlineMeaning = true
        settings.fourGrades = true
        model.update(settings)
        button.performClick(nil)
        XCTAssertNotNil(try self.control(named: "简单"))
        XCTAssertNil(model.inlineWordID)
        try self.pressKey("4", code: 21)
        XCTAssertEqual(button.accessibilityLabel(), "本轮完成")
        XCTAssertFalse(self.hasOpenPopover)
        let previousEnd = try self.inlineButton("endCompletedRound", near: button)
        try self.clickAtCenter(of: self.inlineButton("continueRound", near: button))
        XCTAssertEqual(button.accessibilityLabel(), "bright")
        XCTAssertEqual(model.completed, 0)
        previousEnd.performClick(nil)
        XCTAssertEqual(button.accessibilityLabel(), "bright")

        settings.fourGrades = false
        settings.language = .english
        model.update(settings)
        button.performClick(nil)
        self.flushUI()
        try self.clickAtCenter(of: self.inlineButton("inlineGood", near: button))
        XCTAssertEqual(button.accessibilityLabel(), "Round complete")
        let next = try self.inlineButton("continueRound", near: button)
        XCTAssertEqual(next.title, "Continue")
        try self.clickAtCenter(of: next)
        XCTAssertNotNil(try self.control(named: "There are no words due or new in this deck."))
        XCTAssertEqual(button.accessibilityLabel(), "Round complete")
        let end = try self.inlineButton("endCompletedRound", near: button)
        XCTAssertEqual(end.title, "End")
        try self.clickAtCenter(of: end)
        XCTAssertEqual(button.title, "")
        XCTAssertNotNil(button.image)
        XCTAssertEqual(try XCTUnwrap(button.superview).bounds.size, idleIconSize)
        XCTAssertFalse(self.hasOpenPopover)
        let restored = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        XCTAssertEqual(restored.counts.new, 0)
        withExtendedLifetime(host) {}
    }

    /// 在首个勾的位置交替点击英文和评分，涵盖短词及长释义引起的布局变化。
    @MainActor func testStationarySingleClicksRevealAndRateConsecutiveWords() throws {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        try XCTSkipUnless(session?[kCGSessionOnConsoleKey as String] as? Bool == true && !NSScreen.screens.isEmpty,
                          "此测试需要已登录的 macOS 桌面。")
        let app = NSApplication.shared
        let previousPolicy = app.activationPolicy()
        _ = app.setActivationPolicy(.accessory)
        defer { _ = app.setActivationPolicy(previousPolicy) }
        app.finishLaunching()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let deck = WordDeck(id: "daily", name: "日常英语", words: [
            WordEntry(term: "snow", meaning: "雪"),
            WordEntry(term: "intersection", meaning: "交叉路口，也指两条道路或两条线相交的地方"),
            WordEntry(term: "savory", meaning: "咸香的")
        ])
        let model = AppModel(store: try LearningStore(directory: folder), builtIns: [deck])
        let host = WordBarDelegate()
        host.attach(model)
        let button = try XCTUnwrap(app.windows.compactMap { window in
            window.contentView.flatMap { self.statusButton(in: $0, target: host) }
        }.first)
        model.start()
        button.performClick(nil)
        self.flushUI()
        RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.1))
        let check = try self.inlineButton("inlineGood", near: button)
        let window = try XCTUnwrap(button.window)
        XCTAssertGreaterThanOrEqual(button.bounds.height, 20)
        XCTAssertLessThan(button.bounds.width, 70)
        let shortMeaning = try self.menuText("inlineMeaning", near: button)
        let shortWidth = shortMeaning.bounds.width
        let gradeAreaWidth = button.bounds.width
        let gradeRightEdge = window.convertToScreen(button.convert(button.bounds, to: nil)).maxX
        let checkFrame = check.convert(check.bounds, to: button)
        let content = try XCTUnwrap(window.contentView)
        // 两列的边角也归实际的评分按钮，覆盖之前被外层状态栏吞掉的点击。
        let again = try self.inlineButton("inlineAgain", near: button)
        for grade in [check, again] {
            let rect = grade.convert(grade.bounds, to: button)
            for x in [rect.minX + 0.5, rect.midX, rect.maxX - 0.5] {
                for y in [button.bounds.minY + 0.25, button.bounds.maxY - 0.25] {
                    let edge = NSPoint(x: x, y: y)
                    let hit = content.hitTest(content.superview?.convert(edge, from: button) ?? button.convert(edge, to: nil))
                    XCTAssertTrue(hit === grade || hit?.isDescendant(of: grade) == true, "评分按钮边缘漏点：\(edge)")
                }
            }
        }
        let edge = NSPoint(x: checkFrame.midX, y: button.bounds.maxY - 0.25)
        let point = window.convertPoint(toScreen: button.convert(edge, to: nil))
        for (index, word) in deck.words.enumerated() {
            if index > 0 {
                // 等系统完成菜单栏重排后，比较长短词与之前评分区的实际屏幕右边界。
                RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.05))
                XCTAssertEqual(button.title, word.term, "英文应直接显示在右侧状态项里")
                XCTAssertEqual(button.alignment, .right)
                let wordRect = window.convertToScreen(button.convert(button.bounds, to: nil))
                XCTAssertEqual(wordRect.maxX, gradeRightEdge, accuracy: 1)
                if index == 1 {
                    XCTAssertGreaterThan(wordRect.width, gradeAreaWidth)
                } else {
                    XCTAssertLessThan(wordRect.width, 70)
                }
                try self.click(in: window, at: window.convertPoint(fromScreen: point))
                XCTAssertEqual(model.inlineWordID, word.id)
            }
            // 两次单击的间隔超过系统双击阈值，排除连击手势的影响。
            RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.05))
            let textItem = try self.menuText("inlineMeaning", near: button)
            XCTAssertEqual(textItem.title, word.meaning)
            let textWindow = try XCTUnwrap(textItem.window)
            let textRect = textWindow.convertToScreen(textItem.convert(textItem.bounds, to: nil))
            let gradeRect = window.convertToScreen(button.convert(button.bounds, to: nil))
            XCTAssertLessThanOrEqual(textRect.maxX, gradeRect.minX + 1, "释义应排在评分入口左侧")
            if index == 1 {
                XCTAssertGreaterThan(textItem.bounds.width, shortWidth)
                XCTAssertGreaterThan(textItem.bounds.width, 160)
            }
            let clickPoint = window.convertPoint(fromScreen: point)
            let content = try XCTUnwrap(window.contentView)
            let hit = content.hitTest(content.superview?.convert(clickPoint, from: nil) ?? clickPoint)
            let good = try self.inlineButton("inlineGood", near: button)
            XCTAssertTrue(hit === good || hit?.isDescendant(of: good) == true,
                          "预期点到勾，实际命中 \(String(describing: hit))；屏幕点 \(point)，窗口 \(window.frame)，勾 \(good.convert(good.bounds, to: nil))")
            try self.click(in: window, at: clickPoint)
            XCTAssertFalse(self.hasOpenPopover, "固定位置的单击展开了卡片：\(word.term)")
            guard model.completed == index + 1 else {
                XCTFail("固定位置没有评到当前词：\(word.term)")
                return
            }
        }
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

    /// 找到同一委托的独立文本入口，优先选择当前显示器上的窗口。
    @MainActor private func menuText(_ id: String, near status: NSStatusBarButton) throws -> NSStatusBarButton {
        let host = try XCTUnwrap(status.target as? WordBarDelegate)
        let buttons = NSApp.windows.compactMap { window in
            window.contentView.flatMap { self.statusButton(in: $0, target: host) }
        }.filter { $0.accessibilityIdentifier() == id }
        return try XCTUnwrap(buttons.first { $0.window?.screen == status.window?.screen } ?? buttons.first)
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
                      "菜单栏宿主截获了 \(String(describing: button.accessibilityIdentifier())) 的点击：\(hit)，窗口 \(window.frame)，控件 \(button.convert(button.bounds, to: nil))")
        try self.click(in: window, at: windowPoint)
    }

    /// 向测试窗口指定坐标发送独立的一次按下和抬起，交给 AppKit 自行判断命中控件。
    @MainActor private func click(in window: NSWindow, at windowPoint: NSPoint) throws {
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
