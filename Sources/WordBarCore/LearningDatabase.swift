import Foundation
import SQLite3

/// 学习记录的本地数据库。每次评分只追加一行，SQLite 同时提交卡片状态与该次历史。
final class LearningDatabase {
    private let connection: OpaquePointer

    /// 为学习目录打开数据库，读取失败时向上报告，不重建已有记录。
    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("learning.sqlite3")
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard status == SQLITE_OK, let handle else {
            let reason = String(cString: sqlite3_errstr(status))
            sqlite3_close(handle)
            throw AppTextError("打开学习数据库失败：\(reason)", "Could not open the study database: \(reason)")
        }
        connection = handle
        sqlite3_busy_timeout(connection, 2000)

        // 设置和导入词表各自独立保存，评分以词语和复习次数为唯一键。
        try self.run("CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY, payload TEXT NOT NULL)")
        try self.run("CREATE TABLE IF NOT EXISTS decks (id TEXT PRIMARY KEY, payload TEXT NOT NULL)")
        try self.run("CREATE TABLE IF NOT EXISTS study_round (id INTEGER PRIMARY KEY CHECK (id = 1), payload TEXT NOT NULL)")
        try self.run("""
            CREATE TABLE IF NOT EXISTS reviews (
                word_id TEXT NOT NULL,
                revision INTEGER NOT NULL,
                payload TEXT NOT NULL,
                PRIMARY KEY (word_id, revision)
            )
            """)
        // 最近七天的统计按评分时间读取，老记录沿用 FSRS 日志里的时间。
        try self.run("CREATE INDEX IF NOT EXISTS reviews_by_date ON reviews(json_extract(payload, '$.log.review'))")
        // 选择题答案独立保存，题号唯一，重复点击不会覆盖首次提交。
        try self.run("""
            CREATE TABLE IF NOT EXISTS quiz_answers (
                question_id TEXT PRIMARY KEY,
                word_id TEXT NOT NULL,
                asks_for_word INTEGER NOT NULL,
                is_correct INTEGER NOT NULL,
                answered_at REAL NOT NULL
            )
            """)
    }

    deinit {
        sqlite3_close(connection)
    }

    /// 参数按占位符绑定；查询按行交给调用方，执行或读取失败则抛出原因。
    func run(_ sql: String, _ values: [String] = [], read: ((OpaquePointer) throws -> Void)? = nil) throws {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(connection, sql, -1, &prepared, nil) == SQLITE_OK, let prepared else {
            throw self.databaseError()
        }
        defer { sqlite3_finalize(prepared) }
        for (index, value) in values.enumerated() {
            // SQLite 持有本次绑定的副本，Swift 字符串离开作用域后仍可读取。
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            let status = sqlite3_bind_text(prepared, Int32(index + 1), value, Int32(value.utf8.count), transient)
            guard status == SQLITE_OK else { throw self.databaseError() }
        }
        var status = sqlite3_step(prepared)
        while status == SQLITE_ROW {
            try read?(prepared)
            status = sqlite3_step(prepared)
        }
        guard status == SQLITE_DONE else { throw self.databaseError() }
    }

    /// 按字节长度读取非空列，保留 JSON 和词语中的完整 UTF-8 内容。
    static func data(_ row: OpaquePointer, column: Int32) throws -> Data {
        guard let bytes = sqlite3_column_text(row, column) else {
            throw AppTextError("学习数据库出现缺失字段。", "A field is missing from the study database.")
        }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(row, column)))
    }

    /// 生成带 SQLite 诊断的本地存储错误。
    private func databaseError() -> AppTextError {
        let reason = String(cString: sqlite3_errmsg(connection))
        return AppTextError("读写学习数据库失败：\(reason)", "Could not read or write the study database: \(reason)")
    }
}
