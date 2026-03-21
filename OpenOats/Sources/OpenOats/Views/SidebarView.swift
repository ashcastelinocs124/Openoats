import SwiftUI

enum AppMode: String, CaseIterable, Identifiable {
    case chat
    case meeting

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chat: "Chat"
        case .meeting: "Meeting"
        }
    }

    var icon: String {
        switch self {
        case .chat: "bubble.left.and.bubble.right"
        case .meeting: "mic.fill"
        }
    }
}

struct SidebarView: View {
    @Binding var appMode: AppMode
    @Binding var selectedProject: String?
    let projects: [String]

    var body: some View {
        VStack(spacing: 0) {
            // Mode toggle
            VStack(spacing: 8) {
                ForEach(AppMode.allCases) { mode in
                    Button {
                        appMode = mode
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: mode.icon)
                                .font(.system(size: 13))
                                .frame(width: 20)
                            Text(mode.label)
                                .font(.system(size: 13, weight: .medium))
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(appMode == mode ? Color.accentColor.opacity(0.15) : Color.clear)
                        .foregroundStyle(appMode == mode ? Color.accentColor : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            Divider()
                .padding(.vertical, 12)

            // Project list
            VStack(alignment: .leading, spacing: 4) {
                Text("PROJECTS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .tracking(1)
                    .padding(.horizontal, 16)

                Button {
                    selectedProject = nil
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "tray.full")
                            .font(.system(size: 12))
                            .frame(width: 20)
                        Text("All Notes")
                            .font(.system(size: 13))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(selectedProject == nil ? Color.primary.opacity(0.08) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                ForEach(projects, id: \.self) { project in
                    Button {
                        selectedProject = project
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 12))
                                .frame(width: 20)
                            Text(project)
                                .font(.system(size: 13))
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(selectedProject == project ? Color.primary.opacity(0.08) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            Spacer()

            Divider()
            HStack {
                SettingsLink {
                    HStack(spacing: 6) {
                        Image(systemName: "gear")
                            .font(.system(size: 12))
                        Text("Settings")
                            .font(.system(size: 12))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
        }
        .frame(minWidth: 180, maxWidth: 220)
    }
}
