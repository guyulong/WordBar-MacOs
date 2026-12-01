import Foundation

/// 英文词语与对应释义；同一拼写在不同词库中共享记忆进度。
public struct WordEntry: Codable, Identifiable, Equatable {
    public let term: String
    public let meaning: String

    /// 统一 Unicode 表示并忽略首尾空白，保留 May 和 may 等大小写差异。
    public var id: String {
        term.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }

    public init(term: String, meaning: String) {
        self.term = term
        self.meaning = meaning
    }
}

/// 词库标识保持稳定；词条的原始顺序用于首次学习。
public struct WordDeck: Identifiable, Codable, Equatable {
    public let id: String
    public let name: String
    public let words: [WordEntry]

    public init(id: String, name: String, words: [WordEntry]) {
        self.id = id
        self.name = name
        self.words = words
    }
}

/// 四种回忆结果。两档界面使用 again 和 good，与四档共用历史。
public enum Grade: String, Codable, CaseIterable {
    case again, hard, good, easy
}

/// 学习与展示设置，轮换时间以秒为单位。
public struct Preferences: Codable, Equatable {
    public var deckID = "daily"
    public var roundSize = 10
    public var autoRotate = true
    public var intervalSeconds = 30
    public var fourGrades = false
    public var interleave = false
    /// 两档评分时默认在菜单栏原位展示释义，四档始终展开卡片。
    public var inlineMeaning = true
    /// 默认采用中文，用户切换后随本机学习设置保存。
    public var language: AppLanguage = .chinese
    /// 启用后，在完成本轮评分时进入自测。
    public var quizAfterRound = false

    public init() {}

    /// 恢复旧版设置时仅为新选项补入默认值，已有学习选项仍按原值读取。
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        deckID = try fields.decode(String.self, forKey: .deckID)
        roundSize = try fields.decode(Int.self, forKey: .roundSize)
        autoRotate = try fields.decode(Bool.self, forKey: .autoRotate)
        intervalSeconds = try fields.decode(Int.self, forKey: .intervalSeconds)
        fourGrades = try fields.decode(Bool.self, forKey: .fourGrades)
        interleave = try fields.decode(Bool.self, forKey: .interleave)
        inlineMeaning = try fields.decodeIfPresent(Bool.self, forKey: .inlineMeaning) ?? true
        language = try fields.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .chinese
        quizAfterRound = try fields.decodeIfPresent(Bool.self, forKey: .quizAfterRound) ?? false
    }
}
