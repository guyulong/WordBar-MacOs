import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WordBarCore

/// 启动仅驻留菜单栏的原生应用，交由系统事件循环处理点击和窗口生命周期。
@main
enum WordBarApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = WordBarDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

/// 连接菜单栏按钮、释义弹层和独立设置窗口，所有学习决定由 AppModel 处理。
@MainActor
final class WordBarDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate, NSMenuDelegate {
    private var model: AppModel?
    private var item: NSStatusItem?
    private let panel = NSPopover()
    private var settingsWindow: NSWindow?
    private var quizWindow: NSWindow?
    private let contextMenu = NSMenu()
    private var language: AppLanguage { model?.language ?? .chinese }
    private var inlineControls: NSView?
    private let gradeWidth: CGFloat = 27
    // 空标题会让系统按零内容排版。透明图像保留原生状态项的整行点击高度。
    private let inlineSpacer = NSImage(size: NSSize(width: 1, height: 22), flipped: false) { _ in true }
    private var textItem: NSStatusItem?

    /// 加载本地学习数据后创建菜单栏入口；启动失败时保留原文件并提示原因。
    func applicationDidFinishLaunching(_ notification: Notification) {
        var startupLanguage: AppLanguage = Locale.preferredLanguages.first?.hasPrefix("en") == true ? .english : .chinese
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            let folder = support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.wordbar.WordBar",
                                                        isDirectory: true)
            let store = try LearningStore(directory: folder)
            startupLanguage = store.preferences.language
            let model = AppModel(store: store, builtIns: try Vocabulary.builtInDecks())
            self.attach(model)
        } catch {
            let alert = NSAlert()
            alert.messageText = startupLanguage.text("词隙启动失败", "WordBar could not start")
            alert.informativeText = startupLanguage.errorDescription(error)
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    /// 同一个状态栏项承载空闲图标、当前英文和可独立点击的释义评分按钮。
    func attach(_ model: AppModel) {
        self.model = model
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        item.button?.target = self
        item.button?.action = #selector(statusItemAction(_:))
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseUp])
        contextMenu.autoenablesItems = false
        contextMenu.delegate = self
        let panelController = NSViewController()
        panelController.view = StudyPanelHost(rootView: PanelView(model: model))
        panel.contentViewController = panelController
        panel.contentSize = PanelView.preferredSize(for: model)
        panel.behavior = .transient
        panel.animates = false
        panel.delegate = self
        model.labelDidChange = { [weak self] in self?.refreshLabel() }
        model.dismissPanel = { [weak self] in self?.panel.performClose(nil) }
        model.openSettings = { [weak self] in self?.showSettings() }
        model.requestImport = { [weak self] in self?.chooseFile() }
        model.presentQuiz = { [weak self] in self?.showQuizWindow() }
        model.dismissQuiz = { [weak self] in self?.quizWindow?.close() }
        model.languageDidChange = { [weak self] in self?.refreshLanguage() }
        self.refreshLanguage()
        self.refreshLabel()

        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            nc.addObserver(self, selector: #selector(suspendRotation), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            nc.addObserver(self, selector: #selector(resumeRotation), name: name, object: nil)
        }
    }

    /// 右键或按住 Control 点击时打开原生菜单，普通点击继续学习。
    @objc private func statusItemAction(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.window === sender.window,
           event.type == .rightMouseUp || event.type == .rightMouseDown ||
           (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            NSMenu.popUpContextMenu(contextMenu, with: event, for: sender)
            return
        }
        // 评分区域只处理当前词的评分，文本入口才打开卡片。
        if sender.identifier?.rawValue != "inlineMenuText", model?.inlineWordID != nil, model?.quizIsOpen == false, !panel.isShown {
            // 系统有时把菜单栏上、下沿的点击交给外层按钮，按同一列的实际范围评分。
            if let event = NSApp.currentEvent, event.window === sender.window, event.type == .leftMouseDown {
                let x = sender.convert(event.locationInWindow, from: nil).x
                for case let grade as NSButton in inlineControls?.subviews ?? [] {
                    let frame = grade.convert(grade.bounds, to: sender)
                    if x >= frame.minX && x < frame.maxX {
                        self.rateInline(grade)
                        return
                    }
                }
            }
            return
        }
        self.togglePanel()
    }

    /// 刷新常驻窗口标题和菜单。原位评分按钮共享同一个右键菜单。
    private func refreshLanguage() {
        settingsWindow?.title = language.text("词隙设置", "WordBar Settings")
        quizWindow?.title = language.text("验证复习", "Review Quiz")
        contextMenu.removeAllItems()
        let commands: [(String, Selector)] = [
            (language.text("查看当前单词", "Show Current Word"), #selector(showCurrentCard)),
            (language.text("暂停本轮", "Pause Round"), #selector(toggleRoundPause)),
            (language.text("撤销上次评分", "Undo Last Rating"), #selector(undoRating)),
            (language.text("测验今日所学", "Quiz Today’s Words"), #selector(quizToday)),
            (language.text("测验全部历史", "Quiz All Learned Words"), #selector(quizHistory)),
            (language.text("设置…", "Settings…"), #selector(openMenuSettings))
        ]
        for (title, action) in commands {
            contextMenu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        contextMenu.addItem(.separator())
        let quit = contextMenu.addItem(withTitle: language.text("退出词隙", "Quit WordBar"),
                                       action: #selector(quitFromMenu), keyEquivalent: "q")
        quit.target = self
    }

    /// 按本轮状态显示学习操作。撤销入口标出词语，让用户确认要重新评分的对象。
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let model else { return }
        let studying = model.current != nil && !model.quizIsOpen
        menu.items.first { $0.action == #selector(showCurrentCard) }?.isHidden = !studying || model.isRoundPaused
        if let pause = menu.items.first(where: { $0.action == #selector(toggleRoundPause) }) {
            pause.isHidden = !studying
            pause.title = model.isRoundPaused ? language.text("继续本轮", "Resume Round") : language.text("暂停本轮", "Pause Round")
        }
        if let undo = menu.items.first(where: { $0.action == #selector(undoRating) }) {
            undo.isHidden = model.lastRatedWord == nil || model.quizIsOpen || model.isRoundPaused
            if let word = model.lastRatedWord {
                undo.title = language.text("撤销对「\(word.term)」的评分", "Undo Rating for “\(word.term)”")
            }
        }
    }

    /// 从菜单暂停或继续当前轮次，保留队列与已评词数。
    @objc private func toggleRoundPause() { model?.togglePause() }

    /// 撤销本轮最后一次评分；存储出错时打开卡片显示原因。
    @objc private func undoRating() {
        guard let model, model.lastRatedWord != nil, !model.isRoundPaused, !model.quizIsOpen else { return }
        model.undoLastRating()
        if model.notice != nil, !panel.isShown { self.showCard() }
    }

    /// 直接展开正在学习的单词，沿用卡片的朗读和评分操作。
    @objc private func showCurrentCard() {
        guard let model, model.current != nil, !model.quizIsOpen, !model.isRoundPaused else { return }
        if !panel.isShown { self.showCard() }
    }

    /// 菜单交互期间暂停自动换词。
    func menuWillOpen(_ menu: NSMenu) { model?.setContextMenuOpen(true) }

    /// 结束菜单选择后恢复学习计时。
    func menuDidClose(_ menu: NSMenu) { model?.setContextMenuOpen(false) }

    /// 开始今天已评分词语的测验。
    @objc private func quizToday() { model?.startQuiz(.today) }

    /// 开始从历次学习记录中抽题的测验。
    @objc private func quizHistory() { model?.startQuiz(.history) }

    /// 从右键菜单进入设置。
    @objc private func openMenuSettings() { self.showSettings() }

    /// 从菜单栏退出本应用。
    @objc private func quitFromMenu() { model?.quit() }

    /// 给长词保留有限的菜单栏宽度，完整拼写可在浮层或指针提示中查看。
    private func refreshLabel() {
        guard let item, let button = item.button else { return }
        inlineControls?.removeFromSuperview()
        inlineControls = nil
        button.alignment = .center
        button.setAccessibilityChildren(nil)
        button.setAccessibilityRole(.menuBarItem)
        if let model, !model.isRoundPaused, let word = model.current {
            if model.inlineWordID == word.id {
                self.showInlineAnswer(word, in: button, item: item)
                return
            }
            button.image = nil
            button.title = word.term
            button.cell?.lineBreakMode = .byTruncatingTail
            let font = button.font ?? NSFont.menuBarFont(ofSize: 0)
            let textWidth = (word.term as NSString).size(withAttributes: [.font: font]).width
            textItem?.isVisible = false
            var width = min(160, ceil(textWidth) + 18)
            if model.preferences.inlineMeaning && !model.preferences.fourGrades {
                // 英文直接占用右端评分入口，长词从同一右边界向左延伸。
                button.alignment = .right
                button.image = inlineSpacer
                width = max(2 * gradeWidth, width)
            }
            item.length = width
            button.toolTip = word.term
            button.setAccessibilityLabel(word.term)
        } else if let model, model.isRoundComplete {
            textItem?.isVisible = false
            self.showRoundActions(in: button, item: item, quizIsOpen: model.quizIsOpen)
        } else {
            button.title = ""
            textItem?.isVisible = false
            let paused = model?.isRoundPaused == true
            let title = paused ? language.text("本轮已暂停，点击继续", "Round paused. Click to resume.") : language.text("词隙", "WordBar")
            button.image = self.statusIcon(paused ? "pause.circle" : "book.closed", label: title)
            item.length = NSStatusItem.squareLength
            button.toolTip = paused ? title : language.text("词隙 · 菜单栏背单词", "WordBar · Menu bar vocabulary")
            button.setAccessibilityLabel(title)
        }
    }

    /// 用菜单栏行高承载系统符号，避免由文字切回图标时按符号的对齐区域裁掉上下边缘。
    private func statusIcon(_ name: String, label: String) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: label) else { return nil }
        let side = NSStatusBar.system.thickness
        let icon = NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
            let origin = NSPoint(x: bounds.midX - symbol.size.width / 2, y: bounds.midY - symbol.size.height / 2)
            symbol.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = label
        return icon
    }

    /// 原位显示一行释义及两个评分按钮；长释义可悬停查看或点击展开卡片。
    private func showInlineAnswer(_ word: WordEntry, in button: NSStatusBarButton, item: NSStatusItem) {
        button.title = ""
        button.image = inlineSpacer
        let displayMeaning = word.meaning.components(separatedBy: .newlines).joined(separator: " ")
        let hint = word.meaning + language.text("（点击查看音标和发音）", " (click for pronunciation and audio)")
        self.showMenuMeaning(displayMeaning, help: hint)
        let good = self.gradeButton(symbol: "checkmark", label: language.text("记得", "Remembered"), id: "inlineGood")
        let again = self.gradeButton(symbol: "xmark", label: language.text("不记得", "Forgot"), id: "inlineAgain")
        let controls = [good, again]
        item.length = 2 * gradeWidth
        let row = NSView(frame: button.bounds)
        row.autoresizingMask = [.width, .height]
        button.addSubview(row)
        inlineControls = row
        for (index, control) in controls.enumerated() {
            // 两个按钮平分操作区，从菜单栏顶边到底边都可点击。
            control.frame = NSRect(x: CGFloat(index) * gradeWidth, y: 0,
                                   width: gradeWidth, height: row.bounds.height)
            control.autoresizingMask = [.height]
            row.addSubview(control)
            // 按钮只绑定创建时的词，延迟送达的旧点击不能评到下一题。
            control.menu = contextMenu
            control.cell?.representedObject = word.id
            control.isBordered = false
            control.setButtonType(.momentaryChange)
        }
        button.toolTip = word.term + " · " + word.meaning
        button.setAccessibilityRole(.group)
        button.setAccessibilityLabel(word.term + language.text("，", ", ") + displayMeaning)
        button.setAccessibilityChildren(controls)
    }

    /// 显示轮后选择，测验窗口关闭后才可开始下一轮或回到空闲图标。
    private func showRoundActions(in button: NSStatusBarButton, item: NSStatusItem, quizIsOpen: Bool) {
        let title = language.text("本轮完成", "Round complete")
        let summary = NSTextField(labelWithString: title)
        summary.font = NSFont.menuBarFont(ofSize: 0)
        summary.textColor = .secondaryLabelColor
        let next = NSButton(title: language.text("继续", "Continue"), target: self, action: #selector(continueRound(_:)))
        next.setAccessibilityIdentifier("continueRound")
        let end = NSButton(title: language.text("结束", "End"), target: self, action: #selector(endCompletedRound(_:)))
        end.setAccessibilityIdentifier("endCompletedRound")
        for control in [next, end] {
            control.font = summary.font
            control.isBordered = false
            control.setButtonType(.momentaryChange)
            control.menu = contextMenu
            control.isEnabled = !quizIsOpen
            control.widthAnchor.constraint(equalToConstant: ceil(control.intrinsicContentSize.width) + 8).isActive = true
            control.heightAnchor.constraint(equalToConstant: 21).isActive = true
        }
        button.title = ""
        button.image = inlineSpacer
        let stack = NSStackView(views: [summary, next, end])
        stack.spacing = 1
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 3),
            stack.centerYAnchor.constraint(equalTo: button.centerYAnchor)
        ])
        inlineControls = stack
        item.length = ceil(stack.fittingSize.width) + 6
        button.layoutSubtreeIfNeeded()
        button.toolTip = title
        button.setAccessibilityRole(.group)
        button.setAccessibilityLabel(title)
        button.setAccessibilityChildren([next, end])
    }

    /// 用当前设置开启下一轮。当前词库没有待学词时打开面板显示提示。
    @objc private func continueRound(_ sender: NSButton) {
        guard let model, model.isRoundComplete, !model.quizIsOpen, let inlineControls, sender.isDescendant(of: inlineControls) else { return }
        model.start()
        if model.isRoundComplete, !panel.isShown { self.showCard() }
    }

    /// 只接受当前菜单栏上的结束操作，防止旧控件结束之后启动的新轮次。
    @objc private func endCompletedRound(_ sender: NSButton) {
        guard let model, model.isRoundComplete, !model.quizIsOpen, let inlineControls, sender.isDescendant(of: inlineControls) else { return }
        model.end()
        if model.isRoundComplete, !panel.isShown { self.showCard() }
    }

    /// 创建一个真实的状态栏按钮，勾和叉可分别响应鼠标及辅助功能操作。
    private func gradeButton(symbol: String, label: String, id: String) -> NSButton {
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
        let control = NSButton(image: icon, target: self, action: #selector(rateInline(_:)))
        control.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
        control.toolTip = label
        control.identifier = .init(id)
        control.setAccessibilityIdentifier(id)
        control.setAccessibilityLabel(label)
        return control
    }

    /// 揭示后在评分入口左侧显示中文释义，点释义可展开完整卡片。
    private func showMenuMeaning(_ title: String, help: String) {
        if textItem == nil {
            textItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        }
        guard let textItem, let button = textItem.button else { return }
        button.title = title
        button.toolTip = help
        button.identifier = .init("inlineMenuText")
        button.setAccessibilityIdentifier("inlineMeaning")
        button.setAccessibilityLabel(help)
        button.target = self
        button.action = #selector(statusItemAction(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseUp])
        button.cell?.lineBreakMode = .byTruncatingTail
        let font = button.font ?? NSFont.menuBarFont(ofSize: 0)
        let width = (title as NSString).size(withAttributes: [.font: font]).width
        textItem.length = min(240, ceil(width) + 12)
        textItem.isVisible = true
    }

    /// 向当下显示的词提交两档评分。写入失败时展开卡片显示原因并保留可重试的评分。
    @objc private func rateInline(_ sender: NSButton) {
        guard let wordID = sender.cell?.representedObject as? String, let model, model.inlineWordID == wordID else { return }
        let grade: Grade = sender.identifier?.rawValue == "inlineGood" ? .good : .again
        model.rate(grade, wordID: wordID)
        if !model.quizIsOpen, model.inlineWordID == wordID, model.notice != nil, !panel.isShown {
            self.showCard()
        }
    }

    /// 按当前设置揭示答案。四档评分总是进入卡片，已揭示的菜单栏释义也可展开。
    @objc func togglePanel() {
        guard let model else { return }
        if model.quizIsOpen {
            self.showQuizWindow()
            return
        }
        if model.isRoundPaused {
            model.togglePause()
            return
        }
        if panel.isShown {
            panel.performClose(nil)
            return
        }
        if model.current != nil, model.preferences.inlineMeaning, !model.preferences.fourGrades, model.inlineWordID == nil {
            model.revealInline()
            return
        }
        self.showCard()
    }

    /// 展示学习卡片或空闲面板，面板打开期间固定当前词。
    private func showCard() {
        guard let button = item?.button, let model else { return }
        model.setPanelOpen(true)
        panel.contentSize = PanelView.preferredSize(for: model)
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if panel.isShown {
            panel.contentViewController?.view.window?.makeKey()
        } else {
            model.setPanelOpen(false)
        }
    }

    /// 从外部点击或键盘关闭弹层后，重新安排自动轮换。
    func popoverDidClose(_ notification: Notification) {
        model?.setPanelOpen(false)
    }

    /// 设置窗口复用同一份学习状态，改变配置后立即反映到当前界面。
    private func showSettings() {
        guard let model else { return }
        model.setSettingsOpen(true)
        panel.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.contentSize),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = language.text("词隙设置", "WordBar Settings")
            window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
            window.setContentSize(SettingsView.contentSize)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// 在设置窗口内选择词表，取消选择时保留已有词库。
    private func chooseFile() {
        guard let window = settingsWindow else { return }
        let picker = NSOpenPanel()
        picker.title = language.text("选择双列词表", "Choose a two-column word list")
        picker.prompt = language.text("导入", "Import")
        picker.allowedContentTypes = ["csv", "tsv"].compactMap { UTType(filenameExtension: $0) }
        picker.allowsMultipleSelection = false
        picker.canChooseDirectories = false
        picker.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = picker.url else { return }
            self?.model?.importURL(url)
        }
    }

    /// 在独立窗口呈现选择题，切换语言时沿用同一组题和答题进度。
    private func showQuizWindow() {
        guard let model else { return }
        if quizWindow == nil {
            let size = QuizView.contentSize
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = language.text("验证复习", "Review Quiz")
            window.contentViewController = NSHostingController(rootView: QuizView(model: model))
            window.setContentSize(size)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            quizWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        if quizWindow?.isMiniaturized == true { quizWindow?.deminiaturize(nil) }
        quizWindow?.makeKeyAndOrderFront(nil)
    }

    /// 根据关闭的窗口恢复对应的学习状态，避免关闭设置时误结束测验。
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === quizWindow {
            model?.quizWindowClosed()
        } else if window === settingsWindow {
            model?.setSettingsOpen(false)
        }
    }

    /// 系统休眠时停止计时。
    @objc private func suspendRotation() { model?.setSuspended(true) }

    /// 回到当前桌面时从当前词开始计时。
    @objc private func resumeRotation() { model?.setSuspended(false) }
}

/// 让 AppKit 托管的释义面板响应数字评分键，事件只在此视图所在的窗口内处理。
@MainActor
private final class StudyPanelHost: NSHostingView<PanelView> {
    /// 在窗口查找快捷键时优先处理数字，其他按键继续交给 SwiftUI 控件。
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if self.gradeKey(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// 未被系统当作快捷键的普通数字，也可沿响应链完成评分。
    override func keyDown(with event: NSEvent) {
        if !self.gradeKey(event) { super.keyDown(with: event) }
    }

    /// 根据当前界面的两档或四档配置评分，忽略长按重复事件和带修饰符的组合键。
    private func gradeKey(_ event: NSEvent) -> Bool {
        let model = rootView.model
        guard event.type == .keyDown, event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let word = model.current else { return false }
        let grades: [Grade] = model.preferences.fourGrades ? [.again, .hard, .good, .easy] : [.again, .good]
        guard let characters = event.charactersIgnoringModifiers, let digit = Int(characters),
              (1...grades.count).contains(digit) else { return false }
        if !event.isARepeat { model.rate(grades[digit - 1], wordID: word.id) }
        return true
    }
}
