import SwiftUI

struct ChatView: View {
    let chatEngine: ChatEngine
    let knowledgeBase: KnowledgeBase?
    let settings: AppSettings
    @State private var inputText = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if chatEngine.messages.isEmpty && !chatEngine.isGenerating {
                            emptyState
                        }

                        ForEach(chatEngine.messages) { message in
                            ChatBubble(message: message)
                                .id(message.id)
                        }

                        if chatEngine.isGenerating && !chatEngine.streamingContent.isEmpty {
                            ChatBubble(message: ChatMessage(
                                role: "assistant",
                                content: chatEngine.streamingContent
                            ))
                            .id("streaming")
                        }

                        if chatEngine.isGenerating && chatEngine.streamingContent.isEmpty {
                            HStack {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Searching notes...")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .id("loading")
                        }
                    }
                    .padding(.vertical, 16)
                }
                .onChange(of: chatEngine.messages.count) {
                    if let last = chatEngine.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                .onChange(of: chatEngine.streamingContent) {
                    withAnimation { proxy.scrollTo("streaming", anchor: .bottom) }
                }
            }

            Divider()

            HStack(spacing: 8) {
                TextField("Ask about your notes...", text: $inputText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(1...5)
                    .onSubmit { sendMessage() }

                Button {
                    sendMessage()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(inputText.trimmingCharacters(in: .whitespaces).isEmpty
                            ? Color.secondary.opacity(0.3)
                            : Color.accentColor)
                }
                .buttonStyle(.plain)
                .disabled(inputText.trimmingCharacters(in: .whitespaces).isEmpty || chatEngine.isGenerating)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 36))
                .foregroundStyle(.tertiary)
            Text("Ask about your notes")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Questions are answered using your knowledge base files.")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 80)
    }

    private func sendMessage() {
        let query = inputText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, !chatEngine.isGenerating else { return }
        inputText = ""

        guard let kb = knowledgeBase else { return }
        Task {
            await chatEngine.send(query: query, knowledgeBase: kb, settings: settings)
        }
    }
}

struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: message.role == "user" ? .trailing : .leading, spacing: 4) {
            HStack {
                if message.role == "user" { Spacer(minLength: 60) }

                Text(message.content)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(message.role == "user"
                        ? Color.accentColor.opacity(0.15)
                        : Color.primary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .textSelection(.enabled)

                if message.role != "user" { Spacer(minLength: 60) }
            }

            if let sources = message.sources, !sources.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 9))
                    Text(sources.joined(separator: ", "))
                        .font(.system(size: 10))
                }
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 12)
            }
        }
        .padding(.horizontal, 16)
    }
}
