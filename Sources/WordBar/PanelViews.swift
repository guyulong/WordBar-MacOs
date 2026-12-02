import AppKit
import SwiftUI
import WordBarCore

extension Color {
    /// 品牌文字在暗色界面使用较亮的青绿色，实色按钮始终使用深底白字。
    static let wordBarInk = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.42, green: 0.83, blue: 0.73, alpha: 1)
        }
        return NSColor(srgbRed: 0.07, green: 0.42, blue: 0.36, alpha: 1)
    })
    static let wordBarFill = Color(red: 0.08, green: 0.42, blue: 0.36)
}

/// 从状态栏打开的面板。空闲时选词库，学习时直接显示被点单词的释义与评分。
@MainActor
struct PanelView: View {
    @ObservedObject var model: AppModel

    /// 空闲面板只容纳词库和开始按钮，学习面板另留可滚动的释义区域。
    static func preferredSize(for model: AppModel) -> NSSize {
        if model.current != nil {
            return NSSize(width: 356, height: 374)
        }
        if model.notice != nil {
            return NSSize(width: 356, height: 310)
        }
        return NSSize(width: 356, height: 272)
    }

    var body: some View {
        let size = Self.preferredSize(for: model)
        let text = model.language.text
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "book.closed.fill")
                    .foregroundStyle(Color.wordBarInk)
                    .accessibilityHidden(true)
                Text(text("词隙", "WordBar"))
                    .font(.system(size: 15, weight: .semibold))
                if model.current != nil, let deck = model.selectedDeck {
                    Text(model.language.deckName(deck))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Menu {
                    Button(text("测验今日所学", "Quiz today’s words")) { model.startQuiz(.today) }
                    Button(text("测验全部历史", "Quiz all studied words")) { model.startQuiz(.history) }
                } label: {
                    Label(text("测验", "Quiz"), systemImage: "checklist")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityIdentifier("quizMenu")
                Button(action: model.showSettings) {
                    Image(systemName: "gearshape")
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(text("设置", "Settings"))
                .help(text("设置（⌘,）", "Settings (⌘,)"))
                .keyboardShortcut(",", modifiers: .command)
            }
            if let word = model.current {
                studyCard(word)
            } else {
                idleContent
            }
            if let message = model.notice {
                PanelNotice(message: message)
            }
        }
        .padding(18)
        .frame(width: size.width, height: size.height)
    }

    private var idleContent: some View {
        let text = model.language.text
        let counts = model.counts
        let hasWords = counts.due > 0 || counts.new > 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(text("学习词库", "Deck"))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker(text("学习词库", "Deck"), selection: Binding(
                    get: { model.preferences.deckID },
                    set: { model.selectDeck($0) }
                )) {
                    ForEach(model.decks, id: \.id) { deck in
                        Text(model.language.deckName(deck)).tag(deck.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 196, alignment: .trailing)
                .accessibilityIdentifier("deckPicker")
            }
            HStack(spacing: 16) {
                countColumn(counts.due, label: text("待复习", "Due for review"), color: .wordBarInk)
                Divider().frame(height: 38)
                countColumn(counts.new, label: text("尚未学习", "New words"), color: .primary)
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.wordBarInk.opacity(0.065), in: RoundedRectangle(cornerRadius: 11))
            Spacer(minLength: 0)
            let startTitle = model.isRoundComplete ? text("继续", "Continue") : text("开始学习", "Start studying")
            Button(action: model.start) {
                Label(hasWords ? startTitle : text("当前没有待学词", "No words due"), systemImage: "book")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity, minHeight: 23)
            }
            .buttonStyle(.borderedProminent)
            .tint(.wordBarFill)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!hasWords)
            .accessibilityIdentifier("startRound")
            HStack {
                Text(text("每轮最多 \(model.preferences.roundSize) 词", "Round limit: \(model.preferences.roundSize)"))
                Spacer()
                if model.isRoundComplete {
                    Button(text("结束", "End"), action: model.end)
                        .buttonStyle(.plain)
                } else {
                    Button(text("退出词隙", "Quit WordBar"), action: model.quit)
                        .buttonStyle(.plain)
                        .keyboardShortcut("q", modifiers: .command)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// 用相同宽度展示词库的待复习数和未学数，辅助功能按一项读出标签和数量。
    private func countColumn(_ count: Int, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(count.formatted())
                .font(.system(size: 27, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.language.text("\(label)，\(count) 个词", "\(label): \(count)"))
    }

    /// 将面板按钮与当前词的标识绑定，轮换时的旧按钮无法给另一个词评分。
    private func studyCard(_ word: WordEntry) -> some View {
        let text = model.language.text
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(text("本轮已评", "Reviewed"))
                ProgressView(value: Double(model.completed), total: Double(max(model.roundTotal, 1)))
                    .progressViewStyle(.linear)
                    .tint(.wordBarInk)
                    .accessibilityHidden(true)
                Text("\(model.completed) / \(model.roundTotal)")
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: word.term)
                        .font(.system(size: 29, weight: .medium, design: .serif))
                        .textSelection(.enabled)
                        .accessibilityAddTraits(.isHeader)
                    PronunciationRows(word: word, model: model)
                    Text(verbatim: word.meaning)
                        .font(.system(size: 15))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            .id(word.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11).strokeBorder(Color.primary.opacity(0.08))
                    .allowsHitTesting(false)
            }

            HStack(spacing: 6) {
                gradeButton(.again, title: text("忘了", model.preferences.fourGrades ? "Again" : "Forgot"), key: "1", wordID: word.id)
                if model.preferences.fourGrades {
                    gradeButton(.hard, title: text("困难", "Hard"), key: "2", wordID: word.id)
                    gradeButton(.good, title: text("良好", "Good"), key: "3", wordID: word.id)
                    gradeButton(.easy, title: text("简单", "Easy"), key: "4", wordID: word.id)
                } else {
                    gradeButton(.good, title: text("记得", "Remembered"), key: "2", wordID: word.id)
                }
            }
            HStack {
                Button(text("稍后再看", "See later")) { model.skip(wordID: word.id) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .help(text("放到本轮队尾（→）", "Move to the end of this round (→)"))
                Spacer()
                Button(text("结束本轮", "End round"), action: model.end)
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// 每个评分键都显示数字快捷键。只有面板显示释义时才提供这些操作。
    private func gradeButton(_ grade: Grade, title: String, key: Character, wordID: String) -> some View {
        Button {
            model.rate(grade, wordID: wordID)
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(String(key))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 23)
        }
        .buttonStyle(.bordered)
        .keyboardShortcut(KeyEquivalent(key), modifiers: [])
        .accessibilityLabel(title)
        .help(model.language.text("\(title)（\(String(key))）", "\(title) (\(String(key)))"))
    }
}

/// 先显示可点击的朗读按钮，在后台查询本地音标，避免首次查词阻塞弹层出现。
@MainActor
private struct PronunciationRows: View {
    let word: WordEntry
    @ObservedObject var model: AppModel
    @State private var transcription: (us: String?, uk: String?)?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(model.language.text("美", "US"), accent: .us, ipa: transcription?.us)
            row(model.language.text("英", "UK"), accent: .uk, ipa: transcription?.uk)
        }
        .task(id: word.id) {
            let term = word.term
            let result = await Task.detached(priority: .userInitiated) {
                Pronunciations.lookup(term)
            }.value
            guard !Task.isCancelled else { return }
            transcription = result
        }
    }

    /// 有音标时显示词典原文；导入的词即使没有收录音标也可以用系统语音朗读。
    private func row(_ label: String, accent: SpeechAccent, ipa: String?) -> some View {
        let voiceLabel = model.language.text("朗读\(accent.title)", accent == .us ? "Play US pronunciation" : "Play UK pronunciation")
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.wordBarInk)
            if let ipa {
                Text(verbatim: ipa)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .help(ipa.contains(" · ") ? model.language.text("中点分隔短语中各个词的读音", "Dots separate the pronunciation of each word in this phrase.") : ipa)
            } else if transcription != nil {
                Text(model.language.text("暂无音标", "No transcription"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                model.pronounce(accent, wordID: word.id)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.wordBarInk)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(voiceLabel)
            .help(voiceLabel)
        }
    }
}

/// 面板与设置共用一行反馈区；长消息可以通过悬停或辅助功能完整读取。
struct PanelNotice: View {
    let message: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "info.circle")
                .foregroundStyle(Color.wordBarInk)
                .accessibilityHidden(true)
            Text(verbatim: message)
                .lineLimit(2)
                .textSelection(.enabled)
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(message)
    }
}
