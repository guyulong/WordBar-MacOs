import SwiftUI
import WordBarCore

/// 设置直接反映已保存的学习偏好，导入完成后的结果在窗口底部展示。
@MainActor
struct SettingsView: View {
    @ObservedObject var model: AppModel
    static let contentSize = NSSize(width: 488, height: 628)

    var body: some View {
        let text = model.language.text
        return VStack(spacing: 0) {
            Form {
                Section {
                    Picker("语言 / Language", selection: preference(\.language)) {
                        Text("中文").tag(AppLanguage.chinese)
                        Text("English").tag(AppLanguage.english)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("languagePicker")
                }
                Section {
                    numberSetting(text("每轮词数", "Round size"), unit: text("词", "words"), key: \.roundSize, range: 1...100)
                    Picker(text("出词顺序", "Study order"), selection: preference(\.interleave)) {
                        Text(text("先复习，再学新词", "Reviews first")).tag(false)
                        Text(text("穿插学习（复习 3 词，新词 1 词）", "Mix 3 reviews with 1 new word")).tag(true)
                    }
                    Picker(text("评分方式", "Rating buttons"), selection: preference(\.fourGrades)) {
                        Text(text("两档", "Two")).tag(false)
                        Text(text("四档", "Four")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    if model.preferences.fourGrades {
                        LabeledContent(text("点击单词后", "When a word is clicked"), value: text("展开卡片", "Open card"))
                    } else {
                        Picker(text("点击单词后", "When a word is clicked"), selection: preference(\.inlineMeaning)) {
                            Text(text("菜单栏释义", "Menu bar meaning")).tag(true)
                            Text(text("展开卡片", "Open card")).tag(false)
                        }
                        .pickerStyle(.segmented)
                    }
                    Toggle(text("完成本轮后自动测验", "Start a quiz after each round"), isOn: preference(\.quizAfterRound))
                        .accessibilityIdentifier("quizAfterRound")
                } header: {
                    Text(text("一轮学习", "Study rounds"))
                } footer: {
                    if !model.preferences.fourGrades && model.preferences.inlineMeaning {
                        Text(text("再次点击菜单栏里的释义，可展开卡片查看音标、听发音。", "Click the meaning in the menu bar to open the card and hear its pronunciation."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section(text("菜单栏换词", "Menu bar")) {
                    Picker(text("换词方式", "Advance words"), selection: preference(\.autoRotate)) {
                        Text(text("手动", "Manually")).tag(false)
                        Text(text("定时", "On a timer")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    if model.preferences.autoRotate {
                        numberSetting(text("停留时间", "Time per word"), unit: text("秒", "sec"), key: \.intervalSeconds, range: 1...3600)
                    }
                }
                Section {
                    LabeledContent(text("个人词表", "Personal word list")) {
                        Button(text("导入词表…", "Import file…"), action: model.importFile)
                            .accessibilityIdentifier("importVocabulary")
                    }
                } footer: {
                    Text(text("可导入 UTF-8 编码的 CSV 或 TSV 文件。第一列是词语，第二列是释义。", "Use a UTF-8 CSV or TSV file with the word in the first column and its meaning in the second."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            if let message = model.notice {
                Divider()
                PanelNotice(message: message)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
        }
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
    }

    /// 控件仅改变相应字段，写入失败时继续显示模型中实际保存的设置。
    private func preference<Value>(_ key: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(
            get: { model.preferences[keyPath: key] },
            set: { value in
                var updated = model.preferences
                updated[keyPath: key] = value
                model.update(updated)
            }
        )
    }

    /// 同时提供键入和步进两种输入方式，方便快速调整词数和秒数。
    private func numberSetting(
        _ title: String,
        unit: String,
        key: WritableKeyPath<Preferences, Int>,
        range: ClosedRange<Int>
    ) -> some View {
        let value = preference(key)
        let constrainedValue = Binding<Int>(
            get: { value.wrappedValue },
            set: { value.wrappedValue = min(max($0, range.lowerBound), range.upperBound) }
        )
        return LabeledContent(title) {
            HStack(spacing: 5) {
                TextField(title, value: constrainedValue, format: .number.grouping(.never))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 54)
                    .help(model.language.text("可填写 \(range.lowerBound) 至 \(range.upperBound) \(unit)", "Enter \(range.lowerBound)–\(range.upperBound) \(unit)"))
                Text(unit)
                    .foregroundStyle(.secondary)
                Stepper(title, value: constrainedValue, in: range)
                    .labelsHidden()
                    .accessibilityLabel(model.language.text("调整\(title)", "Adjust \(title.lowercased())"))
            }
        }
    }
}
