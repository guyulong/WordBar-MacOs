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
                questionSection(model.quizQuestions[model.quizIndex])
            } else {
                resultSection(empty: false)
            }
        }
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
    }

    private var scopeTitle: String {
        let text = model.language.text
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
            }
        }
        .accessibilityIdentifier("quizOption\(index)")
    }

    /// 没有题目时说明当前范围；完成后显示答对数量和题目总数。
    private func resultSection(empty: Bool) -> some View {
        let text = model.language.text
        return VStack(spacing: 12) {
            Spacer()
            Image(systemName: empty ? "rectangle.stack" : "checkmark.circle")
                .font(.system(size: 30))
                .foregroundStyle(Color.wordBarInk)
                .accessibilityHidden(true)
            if empty {
                Text(text("暂无可测验的词", "No quiz questions yet"))
                    .font(.title2.weight(.semibold))
                Text(model.quizNotice ?? text("这个范围里须有学过并评分的词，词库中还要有释义不同的词可供选择。",
                                              "A quiz needs a word you have rated in this scope and another word with a different meaning."))
                    .foregroundStyle(.secondary)
            } else {
                Text(text("测验完成", "Quiz complete"))
                    .font(.headline)
                Text("\(model.quizCorrectCount) / \(model.quizQuestions.count)")
                    .font(.system(size: 40, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .accessibilityLabel(text("共 \(model.quizQuestions.count) 题，答对 \(model.quizCorrectCount) 题",
                                             "\(model.quizCorrectCount) correct out of \(model.quizQuestions.count)"))
            }
            Button(text("完成", "Done"), action: model.closeQuiz)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("quizDone")
            Spacer()
        }
        .multilineTextAlignment(.center)
        .padding(22)
        .frame(maxWidth: .infinity)
    }
}
