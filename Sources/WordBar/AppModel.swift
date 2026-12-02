import AppKit
import SwiftUI
import WordBarCore

/// 管理菜单栏学习轮次，启动时先让用户选择是否继续上次保存的进度。
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var preferences: Preferences
    @Published private(set) var decks: [WordDeck]
    @Published private(set) var current: WordEntry?
    @Published private(set) var inlineWordID: String?
    @Published private(set) var roundTotal = 0
    @Published private(set) var completed = 0
    @Published private(set) var isRoundComplete = false
    @Published private(set) var isRoundPaused = false
    @Published private(set) var hasSavedRound = false
    private(set) var lastRatedWord: WordEntry?
    @Published private(set) var notice: String?
    @Published private(set) var counts = (due: 0, new: 0)

    @Published private(set) var activity: [DailyStudyCount] = []
    /// 只保留本次测验的错题和实际误选内容，供成绩页核对与重测。
    struct MissedAnswer: Identifiable {
        let question: QuizQuestion
        let selected: String
        var id: UUID { question.id }
    }

    @Published private(set) var missedAnswers: [MissedAnswer] = []
    @Published private(set) var isRetryingMistakes = false
    @Published private(set) var quizScope: QuizScope = .today
    @Published private(set) var quizQuestions: [QuizQuestion] = []
    @Published private(set) var quizIndex = 0
    @Published private(set) var quizSelection: Int?
    @Published private(set) var quizCorrectCount = 0
    @Published private(set) var quizNotice: String?
    private(set) var quizIsOpen = false
    var presentQuiz: (() -> Void)?
    var dismissQuiz: (() -> Void)?
    var languageDidChange: (() -> Void)?
    var language: AppLanguage { preferences.language }

    var dismissPanel: (() -> Void)?
    var openSettings: (() -> Void)?
    var requestImport: (() -> Void)?
    var labelDidChange: (() -> Void)?

    private let store: LearningStore
    private let builtIns: [WordDeck]
    private let speech = SpeechPlayer()
    private var studyRound: StudyRound?
    private var roundWords: [WordEntry] { studyRound?.words ?? [] }
    private var timer: Timer?
    private var panelOpen = false
    private var settingsOpen = false
    private var contextMenuOpen = false
    private var suspended = false

    var selectedDeck: WordDeck? {
        if let studyRound, hasSavedRound || current != nil {
            return decks.first { $0.id == studyRound.deckID }
                ?? WordDeck(id: studyRound.deckID, name: studyRound.deckName, words: studyRound.words)
        }
        return decks.first { $0.id == preferences.deckID } ?? decks.first
    }

    /// 接入已经打开的本地数据库与内置词库，首次打开时只显示空闲入口。
    init(store: LearningStore, builtIns: [WordDeck]) {
        self.store = store
        self.builtIns = builtIns
        self.decks = builtIns + store.importedDecks
        self.preferences = store.preferences
        do {
            if let saved = try store.unfinishedRound() {
                studyRound = saved
                roundTotal = saved.words.count
                completed = roundTotal - store.remainingWords(in: saved).count
                hasSavedRound = true
            }
        } catch {
            notice = language.text("无法读取上轮进度。", "Could not load the last round. ") + language.errorDescription(error)
        }
        self.refreshCounts()
    }

    /// 统计选中词库在当前时刻的到期词和新词，供开始学习前查看。
    func refreshCounts() {
        guard let deck = selectedDeck else {
            counts = (0, 0)
            return
        }
        counts = store.counts(for: deck, now: Date())
    }

    /// 面板可见时读取最近七天的实际评分，日期或时区变化时可重新统计。
    func refreshActivity() {
        guard panelOpen, current == nil else { return }
        do {
            activity = try store.weeklyActivity(now: Date())
        } catch {
            activity = []
            notice = language.errorDescription(error)
        }
    }

    /// 保存学习设置并重新计算轮换计时，词数和出词顺序在下一轮生效。
    func update(_ prefs: Preferences) {
        do {
            try store.savePreferences(prefs)
            let previousLanguage = language
            if preferences.deckID != store.preferences.deckID {
                lastRatedWord = nil
            }
            preferences = store.preferences
            if language != previousLanguage {
                quizNotice = nil
                languageDidChange?()
            }
            if !preferences.inlineMeaning || preferences.fourGrades {
                inlineWordID = nil
            }
            labelDidChange?()
            notice = nil
            self.refreshCounts()
            self.scheduleRotation()
        } catch {
            notice = language.text("设置未保存。", "Could not save settings. ") + language.errorDescription(error)
        }
    }

    /// 切换下轮使用的词库，当前学习轮次保持同一组词。
    func selectDeck(_ id: String) {
        guard current == nil, !hasSavedRound, decks.contains(where: { $0.id == id }) else { return }
        var prefs = preferences
        prefs.deckID = id
        self.update(prefs)
    }

    /// 从到期词和新词中取出本轮队列，将第一个词显示在菜单栏。
    func start() {
        guard !quizIsOpen, !hasSavedRound, current == nil, let deck = selectedDeck else { return }
        do {
            guard let round = try store.beginRound(for: deck, now: Date()) else {
                self.refreshCounts()
                notice = language.text("这个词库暂时没有待学单词。", "There are no words due or new in this deck.")
                return
            }
            studyRound = round
        } catch {
            notice = language.text("未能开始本轮。", "Could not start this round. ") + language.errorDescription(error)
            return
        }
        lastRatedWord = nil
        roundTotal = roundWords.count
        completed = 0
        isRoundComplete = false
        notice = nil
        self.displayFirst()
        dismissPanel?()
    }

    /// 用户确认继续后才展示原词并启动计时，直接沿用上轮的词义和顺序。
    func resumeSavedRound() {
        guard hasSavedRound, !quizIsOpen else { return }
        hasSavedRound = false
        notice = nil
        self.displayFirst()
        dismissPanel?()
    }

    /// 将当前英文切换为菜单栏释义并停止轮换，待用户对这个词评分。
    func revealInline() {
        guard !quizIsOpen, !isRoundPaused, let word = current, preferences.inlineMeaning, !preferences.fourGrades, !panelOpen else { return }
        inlineWordID = word.id
        self.scheduleRotation()
        labelDidChange?()
    }

    /// 给当前展示释义的词评分。菜单栏只接受两档；保存失败时保留原词供重试。
    func rate(_ grade: Grade, wordID: String) {
        guard !quizIsOpen, !isRoundPaused, let word = current, word.id == wordID else { return }
        if !panelOpen {
            guard inlineWordID == wordID, !preferences.fourGrades, grade == .good || grade == .again else { return }
        }
        do {
            try store.record(grade, for: word, now: Date())
        } catch {
            notice = language.text("评分未保存。", "Could not save your rating. ") + language.errorDescription(error)
            labelDidChange?()
            return
        }
        lastRatedWord = word
        completed += 1
        notice = nil
        isRoundComplete = completed == roundTotal
        if isRoundComplete {
            notice = language.text("本轮完成，已复习 \(completed) 个词。", "Round complete. Words reviewed: \(completed).")
        }
        self.displayFirst()
        dismissPanel?()
        if isRoundComplete, preferences.quizAfterRound {
            self.startQuiz(.round)
        }
    }

    /// 将本轮最近评分的词放回队首。先恢复本地排程，再回退进度，写入失败时保留重试机会。
    func undoLastRating() {
        guard !quizIsOpen, !isRoundPaused, let word = lastRatedWord else { return }
        do {
            try store.undoLastRating(for: word.id)
        } catch {
            notice = language.text("撤销失败。", "Could not undo your rating. ") + language.errorDescription(error)
            return
        }
        lastRatedWord = nil
        completed -= 1
        isRoundComplete = false
        notice = nil
        self.displayFirst()
        dismissPanel?()
    }

    /// 暂停时收起释义并停止朗读和轮换，恢复时从同一英文单词重新开始计时。
    func togglePause() {
        guard current != nil, !quizIsOpen else { return }
        isRoundPaused.toggle()
        self.displayFirst()
        dismissPanel?()
    }

    /// 手动跳过面板中的单词，让它排到本轮队尾，不写入学习记录。
    func skip(wordID: String) {
        guard !quizIsOpen, !isRoundPaused, current?.id == wordID, panelOpen else { return }
        if self.moveToBack() { dismissPanel?() }
    }

    /// 停止本轮或确认结束，清除临时队列与轮后操作，已提交的评分仍保存在本地。
    func end() {
        do {
            try store.endRound()
        } catch {
            notice = language.text("未能结束本轮。", "Could not end this round. ") + language.errorDescription(error)
            return
        }
        let wasAwaitingResume = hasSavedRound
        studyRound = nil
        hasSavedRound = false
        lastRatedWord = nil
        isRoundPaused = false
        isRoundComplete = false
        notice = language.text("本轮已结束，已评分 \(completed) 个词。", "Round ended. Words rated: \(completed).")
        self.displayFirst()
        if wasAwaitingResume {
            notice = nil
            self.refreshCounts()
        } else {
            dismissPanel?()
        }
    }

    /// 显示释义或设置时暂停计时，退出面板后重新给当前词完整的展示时间。
    func setPanelOpen(_ value: Bool) {
        panelOpen = value
        if value {
            self.refreshCounts()
            self.refreshActivity()
        } else {
            speech.stop()
        }
        self.scheduleRotation()
    }

    /// 设置独立窗口的打开状态，避免操作表单时后台继续换词。
    func setSettingsOpen(_ value: Bool) {
        settingsOpen = value
        self.scheduleRotation()
    }

    /// 右键菜单打开时固定状态栏内容，关闭后按正常条件恢复轮换。
    func setContextMenuOpen(_ value: Bool) {
        contextMenuOpen = value
        self.scheduleRotation()
    }

    /// 锁屏和休眠期间暂停轮换，恢复后从当前词重新开始计时。
    func setSuspended(_ value: Bool) {
        suspended = value
        self.scheduleRotation()
    }

    /// 安排计时和执行回调使用同一条件，确保菜单、窗口或手动暂停都能阻止换词。
    private var canRotate: Bool {
        preferences.autoRotate && current != nil && roundTotal - completed > 1 && !isRoundPaused && !quizIsOpen
            && !contextMenuOpen && inlineWordID == nil && !panelOpen && !settingsOpen && !suspended
    }

    /// 到达轮换时间后仅移动队列。已经打开释义时忽略待执行的计时回调。
    func rotateIfReady() {
        guard canRotate else { return }
        self.moveToBack()
    }

    /// 将当前词移动到队尾。最后只剩一个词时保留它等待评分。
    @discardableResult private func moveToBack() -> Bool {
        guard let studyRound, let current else { return false }
        if roundTotal - completed > 1 {
            do {
                self.studyRound = try store.deferWord(current, in: studyRound)
            } catch {
                notice = language.text("换词顺序未保存。", "Could not save the word order. ") + language.errorDescription(error)
                self.scheduleRotation()
                return false
            }
        }
        self.displayFirst()
        return true
    }

    /// 同步菜单栏标题与当前卡片，按最新窗口状态重置轮换。
    private func displayFirst() {
        speech.stop()
        inlineWordID = nil
        current = studyRound.flatMap { store.remainingWords(in: $0).first }
        labelDidChange?()
        self.scheduleRotation()
    }

    /// 一次只创建一个单次计时器，避免唤醒或关闭面板时补跑多个过期事件。
    private func scheduleRotation() {
        timer?.invalidate()
        timer = nil
        guard canRotate else { return }
        let next = Timer(timeInterval: TimeInterval(preferences.intervalSeconds), repeats: false) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.timer === timer else { return }
                self.rotateIfReady()
            }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    /// 将文件解析为个人词库，保存成功后才更新可选择的词库。
    func importURL(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer {
            if access { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let deck = try Vocabulary.parse(Data(contentsOf: url), fileName: url.lastPathComponent)
            try store.saveImportedDeck(deck)
            decks = builtIns + store.importedDecks
            if current == nil, !hasSavedRound {
                self.selectDeck(deck.id)
                guard preferences.deckID == deck.id else { return }
            }
            self.refreshCounts()
            notice = language.text("已导入「\(deck.name)」，共 \(deck.words.count) 个词。", "Imported “\(deck.name)”. Words: \(deck.words.count).")
        } catch {
            notice = language.text("导入失败。", "Import failed. ") + language.errorDescription(error)
        }
    }

    /// 朗读当前面板中的英文，播放失败时给出系统语音提示，学习进度保持不变。
    func pronounce(_ accent: SpeechAccent, wordID: String) {
        guard panelOpen, !isRoundPaused, let word = current, word.id == wordID else { return }
        do {
            try speech.speak(word.term, accent: accent)
            notice = nil
        } catch {
            notice = language.errorDescription(error)
        }
    }

    /// 按本轮、今天或全部历史出题。手动进入测验会暂停当前词，结束后继续原学习轮次。
    func startQuiz(_ scope: QuizScope) {
        if quizIsOpen && !isRetryingMistakes && quizScope == scope && quizIndex < quizQuestions.count {
            presentQuiz?()
            return
        }
        quizIsOpen = true
        if isRoundComplete { labelDidChange?() }
        self.scheduleRotation()
        dismissPanel?()
        quizScope = scope
        isRetryingMistakes = false
        missedAnswers = []
        quizIndex = 0
        quizSelection = nil
        quizCorrectCount = 0
        quizNotice = nil
        do {
            let limit = scope == .round ? roundWords.count : preferences.roundSize
            quizQuestions = try store.makeQuiz(scope: scope, roundWords: roundWords, decks: decks, now: Date(), limit: limit)
        } catch {
            quizQuestions = []
            quizNotice = language.errorDescription(error)
        }
        presentQuiz?()
    }

    /// 只提交当前题的一次选择。先保存独立测验记录，再显示反馈，避免错算学习评分。
    func answerQuiz(_ index: Int, questionID: UUID) {
        guard quizIsOpen, quizSelection == nil, quizQuestions.indices.contains(quizIndex) else { return }
        let question = quizQuestions[quizIndex]
        guard question.id == questionID, question.choices.indices.contains(index) else { return }
        do {
            try store.recordQuizAnswer(question, selected: index, now: Date())
            quizNotice = nil
            quizSelection = index
            if index == question.correctIndex {
                quizCorrectCount += 1
            } else {
                missedAnswers.append(MissedAnswer(question: question, selected: question.choices[index]))
            }
        } catch {
            quizNotice = language.text("答案未保存。", "Could not save your answer. ") + language.errorDescription(error)
        }
    }

    /// 已作答后切到下一题。最后一题之后由窗口展示本次成绩。
    func advanceQuiz() {
        guard quizIsOpen, quizSelection != nil, quizIndex < quizQuestions.count else { return }
        quizSelection = nil
        quizIndex += 1
    }

    /// 在成绩页用本次错题开启新一组练习，后续答题照常写入独立测验记录。
    func retryMistakes() {
        guard quizIsOpen, quizIndex == quizQuestions.count, !missedAnswers.isEmpty else { return }
        quizQuestions = missedAnswers.shuffled().map { $0.question.shuffledForRetry() }
        quizIndex = 0
        quizSelection = nil
        quizCorrectCount = 0
        missedAnswers = []
        quizNotice = nil
        isRetryingMistakes = true
    }

    /// 关闭测验窗口，无论通过按钮还是窗口关闭键均恢复原轮次。
    func closeQuiz() {
        guard quizIsOpen else { return }
        self.quizWindowClosed()
        dismissQuiz?()
    }

    /// 响应原生窗口的关闭事件，未答题不会产生记录，重新启动当前词的计时。
    func quizWindowClosed() {
        guard quizIsOpen else { return }
        quizIsOpen = false
        if isRoundComplete { labelDidChange?() }
        self.scheduleRotation()
    }

    /// 从主面板打开学习设置。
    func showSettings() { openSettings?() }

    /// 打开系统文件选择器，选择双列词表。
    func importFile() { requestImport?() }

    /// 评分和队列在操作时已保存，普通退出与系统关机都可从同一位置继续。
    func quit() { NSApp.terminate(nil) }
}
