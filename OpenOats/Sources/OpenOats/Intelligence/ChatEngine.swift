import Foundation
import Observation

/// RAG chat engine: searches KB for context, builds a prompt, streams LLM response.
@Observable
@MainActor
final class ChatEngine {
    @ObservationIgnored nonisolated(unsafe) private var _messages: [ChatMessage] = []
    private(set) var messages: [ChatMessage] {
        get { access(keyPath: \.messages); return _messages }
        set { withMutation(keyPath: \.messages) { _messages = newValue } }
    }

    @ObservationIgnored nonisolated(unsafe) private var _isGenerating = false
    private(set) var isGenerating: Bool {
        get { access(keyPath: \.isGenerating); return _isGenerating }
        set { withMutation(keyPath: \.isGenerating) { _isGenerating = newValue } }
    }

    @ObservationIgnored nonisolated(unsafe) private var _streamingContent = ""
    private(set) var streamingContent: String {
        get { access(keyPath: \.streamingContent); return _streamingContent }
        set { withMutation(keyPath: \.streamingContent) { _streamingContent = newValue } }
    }

    private let client = OpenRouterClient()
    private var currentTask: Task<Void, Never>?

    func send(
        query: String,
        knowledgeBase: KnowledgeBase,
        settings: AppSettings
    ) async {
        let userMessage = ChatMessage(role: "user", content: query)
        messages.append(userMessage)
        isGenerating = true
        streamingContent = ""

        let results = await knowledgeBase.search(query: query, topK: 5)

        let contextBlock = results.isEmpty
            ? "No relevant notes found."
            : results.enumerated().map { i, r in
                "[\(i + 1)] From \(r.sourceFile) > \(r.headerContext):\n\(r.text)"
            }.joined(separator: "\n\n")

        let systemPrompt = """
        You are Openola, a helpful assistant that answers questions based on the user's notes and meeting transcripts. \
        Use the provided context to answer accurately. If the context doesn't contain the answer, say so. \
        Cite sources by filename when relevant.
        """

        let userPrompt = """
        Context from my notes:

        \(contextBlock)

        Question: \(query)
        """

        let llmMessages: [OpenRouterClient.Message] = [
            .init(role: "system", content: systemPrompt),
            .init(role: "user", content: userPrompt)
        ]

        let apiKey: String?
        let baseURL: URL?
        let model: String

        switch settings.llmProvider {
        case .openRouter:
            apiKey = settings.openRouterApiKey.isEmpty ? nil : settings.openRouterApiKey
            baseURL = nil
            model = settings.selectedModel
        case .ollama:
            apiKey = nil
            let base = settings.ollamaBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            baseURL = URL(string: base + "/v1/chat/completions")
            model = settings.ollamaLLMModel
        case .openAI:
            apiKey = settings.openAIApiKey.isEmpty ? nil : settings.openAIApiKey
            baseURL = URL(string: "https://api.openai.com/v1/chat/completions")
            model = settings.openAIModel
        }

        let sources = results.map { $0.sourceFile }
        let task = Task { [weak self] in
            do {
                let stream = await self?.client.streamCompletion(
                    apiKey: apiKey,
                    model: model,
                    messages: llmMessages,
                    maxTokens: 2048,
                    baseURL: baseURL
                )
                guard let stream else { return }

                for try await chunk in stream {
                    guard !Task.isCancelled else { return }
                    self?.streamingContent += chunk
                }

                if let content = self?.streamingContent, !content.isEmpty {
                    let assistantMessage = ChatMessage(
                        role: "assistant",
                        content: content,
                        sources: sources.isEmpty ? nil : Array(Set(sources))
                    )
                    self?.messages.append(assistantMessage)
                }
            } catch {
                let errorMessage = ChatMessage(
                    role: "assistant",
                    content: "Error: \(error.localizedDescription)"
                )
                self?.messages.append(errorMessage)
            }
            self?.streamingContent = ""
            self?.isGenerating = false
        }
        currentTask = task
        await task.value
    }

    func loadHistory(from directory: URL) {
        messages = ChatHistoryStore.load(from: directory)
    }

    func saveHistory(to directory: URL) {
        ChatHistoryStore.save(messages, to: directory)
    }

    func clearHistory() {
        currentTask?.cancel()
        currentTask = nil
        messages = []
        streamingContent = ""
        isGenerating = false
    }
}
