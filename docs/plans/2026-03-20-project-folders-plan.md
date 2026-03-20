# Project Folders — Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Let users organize meetings by project folders. Each project scopes the KB for suggestions and saves transcripts/recordings into its subfolder.

**Architecture:** Projects are subfolder names stored in AppSettings. When a project is active, KnowledgeBase indexes only that subfolder, and TranscriptLogger/AudioRecorder output into it. A project picker appears when starting a session.

**Tech Stack:** Swift 6.2, SwiftUI, AppSettings (UserDefaults), FileManager

**IMPORTANT:** All AppSettings properties MUST use `@ObservationIgnored nonisolated(unsafe)` backing storage with manual `access(keyPath:)` / `withMutation(keyPath:)`. Standard `@Observable` properties crash on macOS 26.

---

## Task 1: Add Project Settings to AppSettings

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Settings/AppSettings.swift`

**Step 1: Add project properties**

Add after the existing `botDisplayName` property:

```swift
    @ObservationIgnored nonisolated(unsafe) private var _projects: [String]
    var projects: [String] {
        get { access(keyPath: \.projects); return _projects }
        set {
            withMutation(keyPath: \.projects) {
                _projects = newValue
                UserDefaults.standard.set(newValue, forKey: "projects")
            }
        }
    }

    @ObservationIgnored nonisolated(unsafe) private var _activeProject: String?
    var activeProject: String? {
        get { access(keyPath: \.activeProject); return _activeProject }
        set {
            withMutation(keyPath: \.activeProject) {
                _activeProject = newValue
                UserDefaults.standard.set(newValue, forKey: "activeProject")
            }
        }
    }
```

**Step 2: Initialize in `init()`**

Add before the `showLiveTranscript` defaults block:

```swift
        self._projects = defaults.stringArray(forKey: "projects") ?? []
        self._activeProject = defaults.string(forKey: "activeProject")
```

**Step 3: Add computed helper for the active project's folder URL**

Add alongside the existing `kbFolderURL` computed property:

```swift
    /// The folder URL for the active project, or nil if no project is active.
    var activeProjectFolderURL: URL? {
        guard let project = activeProject, !project.isEmpty else { return nil }
        return URL(fileURLWithPath: notesFolderPath).appendingPathComponent(project)
    }

    /// The KB folder to index: project subfolder if active, otherwise the configured KB folder.
    var effectiveKBFolderURL: URL? {
        if let projectURL = activeProjectFolderURL {
            return projectURL
        }
        return kbFolderURL
    }

    /// The output directory for transcripts/recordings: project subfolder if active, otherwise notes folder.
    var effectiveOutputDirectory: URL {
        if let projectURL = activeProjectFolderURL {
            return projectURL
        }
        return URL(fileURLWithPath: notesFolderPath)
    }
```

**Step 4: Add helper to create a project folder on disk**

```swift
    func createProject(_ name: String) {
        guard !name.isEmpty, !projects.contains(name) else { return }
        let folderURL = URL(fileURLWithPath: notesFolderPath).appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        projects.append(name)
    }

    func deleteProject(_ name: String) {
        projects.removeAll { $0 == name }
        if activeProject == name { activeProject = nil }
        // Don't delete the folder on disk — user might have files there
    }
```

**Step 5: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | grep -E "(error:|Build complete)"`

**Step 6: Commit**

```bash
git add OpenOats/Sources/OpenOats/Settings/AppSettings.swift
git commit -m "feat: add project list and active project to AppSettings"
```

---

## Task 2: Project Picker in ContentView

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Views/ContentView.swift`

**Step 1: Add project picker state to ViewState**

In the `ViewState` struct, add:
```swift
        var projects: [String] = []
        var activeProject: String?
```

**Step 2: Add project picker UI**

In `rootContent`, find the audio source mode selector section. RIGHT AFTER the `Divider()` that follows the bot controls (or after the mode selector if no bot controls are shown), add:

```swift
            // Project picker (only shown if projects exist)
            if !viewState.projects.isEmpty {
                HStack(spacing: 8) {
                    Text("Project:")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    Picker("", selection: Binding(
                        get: { viewState.activeProject ?? "" },
                        set: { settings.activeProject = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("All Notes").tag("")
                        ForEach(viewState.projects, id: \.self) { project in
                            Text(project).tag(project)
                        }
                    }
                    .frame(maxWidth: 200)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
```

**Step 3: Update refreshViewState()**

Add:
```swift
        nextViewState.projects = settings.projects
        nextViewState.activeProject = settings.activeProject
```

**Step 4: Update startSession() to scope output directories**

In `startSession()`, before `await transcriptLogger?.startSession()`, add:

```swift
            // Scope output to active project folder
            let outputDir = settings.effectiveOutputDirectory
            try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
            await transcriptLogger?.updateDirectory(outputDir)
            audioRecorder?.updateDirectory(outputDir)
```

**Step 5: Update indexKBIfNeeded() to use effectiveKBFolderURL**

Replace the existing `indexKBIfNeeded()`:

```swift
    private func indexKBIfNeeded() {
        guard let url = settings.effectiveKBFolderURL, let kb = knowledgeBase else { return }
        Task {
            kb.clear()
            await kb.index(folderURL: url)
        }
    }
```

**Step 6: Add synchronization for project changes**

In `ViewState`, add an `observedActiveProject` state alongside the other observed properties:

Add `@State private var observedActiveProject: String?` to ContentView's properties.

In `synchronizeDerivedState()`, add:
```swift
        if currentViewState.activeProject != observedActiveProject {
            observedActiveProject = currentViewState.activeProject
            indexKBIfNeeded()
        }
```

**Step 7: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | grep -E "(error:|Build complete)"`

**Step 8: Commit**

```bash
git add OpenOats/Sources/OpenOats/Views/ContentView.swift
git commit -m "feat: add project picker and scope KB/output to active project"
```

---

## Task 3: Project Management in SettingsView

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Views/SettingsView.swift`

**Step 1: Add state for new project name**

Add to SettingsView's state properties:
```swift
@State private var newProjectName = ""
```

**Step 2: Add Projects section**

Add a new `Section("Projects")` BEFORE the "Knowledge Base" section:

```swift
            Section("Projects") {
                Text("Organize meetings by project. Each project gets its own knowledge base subfolder and saves recordings there.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                ForEach(settings.projects, id: \.self) { project in
                    HStack {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(project)
                            .font(.system(size: 12))
                        Spacer()
                        Button(role: .destructive) {
                            settings.deleteProject(project)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    TextField("New project name", text: $newProjectName)
                        .font(.system(size: 12))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addProject() }

                    Button("Add") { addProject() }
                        .font(.system(size: 12))
                        .disabled(newProjectName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
```

**Step 3: Add the addProject() function**

```swift
    private func addProject() {
        let name = newProjectName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        settings.createProject(name)
        newProjectName = ""
    }
```

**Step 4: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | grep -E "(error:|Build complete)"`

**Step 5: Commit**

```bash
git add OpenOats/Sources/OpenOats/Views/SettingsView.swift
git commit -m "feat: add project management section to SettingsView"
```

---

## Task 4: Tag Sessions with Project Name

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Models/Models.swift`
- Modify: `OpenOats/Sources/OpenOats/App/AppCoordinator.swift`

**Step 1: Add `project` field to `SessionIndex`**

In `Models.swift`, add to the `SessionIndex` struct:
```swift
    var project: String?
```

**Step 2: Pass project when building SessionIndex in AppCoordinator**

In `AppCoordinator.swift`, find `finalizeSession()` where `SessionIndex` is constructed. Add the project parameter:

```swift
        let project = await MainActor.run { transcriptStore.activeProject }
```

Wait — the project is on `AppSettings`, not `transcriptStore`. Read `AppCoordinator.finalizeSession()` to find where `SessionIndex` is built, and pass the active project from settings.

Actually, the simplest approach: store the project on the `SessionIndex` at build time. In `ContentView.startSession()`, capture the active project. In `AppCoordinator.finalizeSession()`, it builds the `SessionIndex`. We need to pass the project name through.

**Simpler approach:** Add a `sessionProject: String?` property on `AppCoordinator` that gets set when a session starts, and read it when building the `SessionIndex`.

In `AppCoordinator.swift`, add:
```swift
    @ObservationIgnored nonisolated(unsafe) private var _sessionProject: String?
    var sessionProject: String? {
        get { access(keyPath: \.sessionProject); return _sessionProject }
        set { withMutation(keyPath: \.sessionProject) { _sessionProject = newValue } }
    }
```

In `ContentView.startSession()`, before `await coordinator.startSession(...)`:
```swift
            coordinator.sessionProject = settings.activeProject
```

In `AppCoordinator.finalizeSession()`, when building `SessionIndex`, add `project: sessionProject`.

In `finalizeSession()` cleanup, add: `sessionProject = nil`

**Step 3: Verify build and commit**

```bash
git add OpenOats/Sources/OpenOats/Models/Models.swift OpenOats/Sources/OpenOats/App/AppCoordinator.swift OpenOats/Sources/OpenOats/Views/ContentView.swift
git commit -m "feat: tag sessions with active project name"
```

---

## Task 5: Build, Install, and Test

**Step 1: Full build**

```bash
cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | grep -E "(error:|Build complete)"
```

**Step 2: Install and launch**

```bash
pkill -f "Openola" 2>/dev/null; sleep 1
rm -rf /Applications/Openola.app
cd /Users/ash/Desktop/Openoats && SKIP_SIGN=1 ./scripts/build_swift_app.sh
open /Applications/Openola.app
```

**Step 3: Manual test**

1. Settings → Projects → Add "CS 410" and "Startup"
2. Verify folders created at `~/Documents/Openola/CS 410/` and `~/Documents/Openola/Startup/`
3. Put a test `.md` file in `~/Documents/Openola/CS 410/`
4. In main window, select "CS 410" from project picker
5. Start a session → verify suggestions come from CS 410 folder only
6. Stop session → verify transcript saved in `~/Documents/Openola/CS 410/`
7. Switch to "All Notes" → verify KB re-indexes full folder
