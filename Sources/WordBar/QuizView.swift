import SwiftUI
import WordBarCore

/// 独立的测验窗口。选择答案后停在当前题以便核对，完成后显示整组成绩。
@MainActor
struct QuizView: View {
    @ObservedObject var model: AppModel
    static let contentSize = NSSize(width: 512, height: 490)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(scopeTitle, systemImage: "checklist")
                    .font(.headline)
                    .foregroundStyle(Color.wordBarInk)
                Spacer()
                if model.quizQuestions.indices.contains(model.quizIndex) {
                    Text(model.language.text("第 \(model.quizIndex + 1) / \(model.quizQuestions.count) 题",
                                             "Question \(model.quizIndex + 1) of \(model.quizQuestions.count)"))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 15)
            Divider()
            if model.quizQuestions.isEmpty {
                resultSection(empty: true)
            } else if model.quizQuestions.indices.contains(model.quizIndex) {
                ProgressView(value: Double(model.quizIndex), total: Double(model.quizQuestions.count))
                    .tint(.wordBarInk)
                    .progressViewStyle(.linear)
                    .accessibilityHidden(true)
                questionSection(model.quizQuestions[model.quizIndex])
            } else {
                resultSection(empty: false)
            }
        }
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
    }

    private var scopeTitle: String {
        let text = model.language.text
        if model.isRetryingMistakes { return text("错题重测", "Retry missed words") }
        switch model.quizScope {
        case .round: return text("本轮测验", "Round quiz")
        case .today: return text("今日所学测验", "Today’s words")
        case .history: return text("全部历史测验", "All studied words")
        }
    }

    /// 题干和所有候选项置于可滚动区域，长释义或短语不会遮住翻页按钮。
    private func questionSection(_ question: QuizQuestion) -> some View {
        let text = model.language.text
        let finalQuestion = model.quizIndex + 1 == model.quizQuestions.count
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(question.asksForWord ? text("选择对应的词语", "Choose the matching word")
                                              : text("选择对应的释义", "Choose the matching meaning"))
                        .foregroundStyle(.secondary)
                    Text(verbatim: question.asksForWord ? question.word.meaning : question.word.term)
                        .font(question.asksForWord ? .title3.weight(.medium) : .system(size: 26, weight: .medium, design: .serif))
                        .textSelection(.enabled)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 7) {
                        ForEach(question.choices.indices, id: \.self) { index in
                            choice(question, index: index)
                        }
                    }
                    if let message = model.quizNotice {
                        Text(verbatim: message)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
            }
            .id(question.id)
            Divider()
            HStack(spacing: 8) {
                if let selected = model.quizSelection {
                    if selected == question.correctIndex {
                        Label(text("答对了", "Correct"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.wordBarInk)
                    } else {
                        Label(text("答错了，正确选项是 \(question.correctIndex + 1)",
                                   "Incorrect. The answer is option \(question.correctIndex + 1)."),
                              systemImage: "xmark.circle")
                            .foregroundStyle(.primary)
                    }
                }
                Spacer()
                Button(finalQuestion ? text("查看成绩", "See results") : text("下一题", "Next question"),
                       action: model.advanceQuiz)
                    .buttonStyle(.borderedProminent)
                    .tint(.wordBarFill)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.quizSelection == nil)
                    .accessibilityIdentifier("quizNext")
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
        }
    }

    /// 提交后直接在正确答案和误选项旁标明结果，标记同时包含文字和图案。
    private func choice(_ question: QuizQuestion, index: Int) -> some View {
        let text = model.language.text
        let answered = model.quizSelection != nil
        let correct = answered && index == question.correctIndex
        let wrong = answered && !correct && model.quizSelection == index
        var result = ""
        var color = Color.secondary
        if correct {
            result = text("正确答案", "Correct answer")
            color = .wordBarInk
        } else if wrong {
            result = text("你的选择", "Your answer")
            color = .red
        }
        let option = HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(index + 1)")
                .monospacedDigit()
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text(verbatim: question.choices[index])
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if !result.isEmpty {
                Label {
                    Text(result).foregroundStyle(.primary)
                } icon: {
                    Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(color)
                }
                .font(.caption)
                .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(correct || wrong ? 0.075 : 0.045), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(color.opacity(correct || wrong ? 0.6 : 0.14)) }
        .contentShape(Rectangle())
        return Group {
            if answered {
                option.accessibilityElement(children: .combine)
            } else {
                Button {
                    model.answerQuiz(index, questionID: question.id)
                } label: {
                    option
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
            }
        }
        .accessibilityIdentifier("quizOption\(index)")
    }

    /// 空题组说明出题条件；成绩页列出本次误选及正确词义，支持只重测错题。
    @ViewBuilder
    private func resultSection(empty: Bool) -> some View {
        let text = model.language.text
        if empty {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "rectangle.stack").font(.largeTitle).foregroundStyle(Color.wordBarInk)
                Text(text("暂无可测验的词", "No quiz questions yet")).font(.title2.weight(.semibold))
                Text(model.quizNotice ?? text("这个范围里须有学过并评分的词，词库中还要有释义不同的词可供选择。",
                                              "A quiz needs a word you have rated in this scope and another word with a different meaning."))
                    .foregroundStyle(.secondary)
                Button(text("完成", "Done"), action: model.closeQuiz)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("quizDone")
                Spacer()
            }
            .multilineTextAlignment(.center)
            .padding(22)
            .frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    let fraction = Double(model.quizCorrectCount) / Double(model.quizQuestions.count)
                    ZStack {
                        Circle().stroke(Color.secondary.opacity(0.16), lineWidth: 6)
                        Circle().trim(from: 0, to: fraction)
                            .stroke(Color.wordBarInk, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                            .font(.headline.monospacedDigit())
                    }
                    .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(text("测验完成", "Quiz complete")).font(.title2.weight(.semibold))
                        Text(text("共 \(model.quizQuestions.count) 题，答对 \(model.quizCorrectCount) 题",
                                  "\(model.quizCorrectCount) correct out of \(model.quizQuestions.count)"))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.wordBarInk.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))

                if !model.missedAnswers.isEmpty {
                    Text(text("错题回顾 · \(model.missedAnswers.count)", "Missed words · \(model.missedAnswers.count)"))
                        .font(.headline)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(model.missedAnswers) { miss in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: miss.question.word.term).font(.system(size: 19, weight: .medium, design: .serif))
                                    Text(verbatim: miss.question.word.meaning)
                                    Text(text("你的选择：\(miss.selected)", "Your answer: \(miss.selected)"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Divider()
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack {
                    if !model.missedAnswers.isEmpty {
                        Button(text("重测错题", "Retry missed words"), action: model.retryMistakes)
                            .accessibilityIdentifier("quizRetry")
                    }
                    Spacer()
                    Button(text("完成", "Done"), action: model.closeQuiz)
                        .buttonStyle(.borderedProminent)
                        .tint(.wordBarFill)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("quizDone")
                }
            }
            .padding(22)
        }
    }
}
