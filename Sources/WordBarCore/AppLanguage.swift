import Foundation

/// 应用内文字语言。词语、学习释义和用户命名的词库沿用其原始内容。
public enum AppLanguage: String, Codable, CaseIterable {
    case chinese, english

    /// 从同一条消息的中英文版本中选取当前语言的文案。
    public func text(_ chinese: String, _ english: String) -> String {
        switch self {
        case .chinese: return chinese
        case .english: return english
        }
    }

    /// 根据稳定标识翻译内置库名，导入词库显示用户自己的文件名。
    public func deckName(_ deck: WordDeck) -> String {
        builtInDeckName(deck.id) ?? deck.name
    }

    /// 为界面和加载错误提供同一份内置库名。未知标识由调用方使用原名称。
    func builtInDeckName(_ id: String) -> String? {
        switch id {
        case "daily": return text("日常英语", "Everyday English")
        case "cet4": return text("四级词汇", "CET-4 Vocabulary")
        case "cet6": return text("六级词汇", "CET-6 Vocabulary")
        default: return nil
        }
    }

    /// 业务错误使用应用内语言；系统或外部库错误沿用原始诊断信息。
    public func errorDescription(_ error: Error) -> String {
        if let appError = error as? AppTextError {
            return text(appError.chinese, appError.english)
        }
        return error.localizedDescription
    }
}

/// 保存在错误中的双语诊断。调用者可以在显示时选择语言，旧调用仍获得中文说明。
public struct AppTextError: LocalizedError {
    fileprivate let chinese: String
    fileprivate let english: String

    /// 为同一个错误提供等价的中文和英文说明，两种文案都可包含出错的行号等信息。
    public init(_ chinese: String, _ english: String) {
        self.chinese = chinese
        self.english = english
    }

    public var errorDescription: String? { chinese }
}
