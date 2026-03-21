import SwiftUI

struct MainAppView: View {
    @Bindable var settings: AppSettings
    @Environment(AppCoordinator.self) private var coordinator
    @State private var appMode: AppMode = .chat
    @State private var chatEngine = ChatEngine()
    @State private var knowledgeBase: KnowledgeBase?
    @State private var selectedProject: String?

    var body: some View {
        NavigationSplitView {
            SidebarView(
                appMode: $appMode,
                selectedProject: $selectedProject,
                projects: settings.projects
            )
        } detail: {
            Group {
                switch appMode {
                case .chat:
                    ChatView(
                        chatEngine: chatEngine,
                        knowledgeBase: knowledgeBase,
                        settings: settings
                    )
                case .meeting:
                    ContentView(settings: settings)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
        .task {
            let kb = KnowledgeBase(settings: settings)
            knowledgeBase = kb
            indexKB(kb)
            chatEngine.loadHistory(from: settings.effectiveOutputDirectory)
        }
        .onChange(of: selectedProject) {
            settings.activeProject = selectedProject
            if let kb = knowledgeBase {
                kb.clear()
                indexKB(kb)
            }
            chatEngine.saveHistory(to: settings.effectiveOutputDirectory)
            chatEngine.clearHistory()
            chatEngine.loadHistory(from: settings.effectiveOutputDirectory)
        }
        .onChange(of: appMode) {
            if appMode == .meeting {
                chatEngine.saveHistory(to: settings.effectiveOutputDirectory)
            }
        }
    }

    private func indexKB(_ kb: KnowledgeBase) {
        guard let url = settings.effectiveKBFolderURL else { return }
        Task {
            await kb.index(folderURL: url)
        }
    }
}
