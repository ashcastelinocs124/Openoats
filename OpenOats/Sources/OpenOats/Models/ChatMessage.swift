import Foundation

struct ChatMessage: Identifiable, Codable, Sendable {
    let id: UUID
    let role: String  // "user" or "assistant"
    let content: String
    let timestamp: Date
    let sources: [String]?  // KB source files referenced in this response

    init(role: String, content: String, sources: [String]? = nil) {
        self.id = UUID()
        self.role = role
        self.content = content
        self.timestamp = Date()
        self.sources = sources
    }
}

/// Manages chat history persistence per project.
enum ChatHistoryStore {
    static func load(from directory: URL) -> [ChatMessage] {
        let url = directory.appendingPathComponent("chat_history.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ChatMessage].self, from: data)) ?? []
    }

    static func save(_ messages: [ChatMessage], to directory: URL) {
        let url = directory.appendingPathComponent("chat_history.json")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(messages) else { return }
        try? data.write(to: url)
    }
}
