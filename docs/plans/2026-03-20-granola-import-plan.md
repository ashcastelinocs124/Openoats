# Granola Notes Import — Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Add an "Import Notes" button to Openola that copies exported Granola Markdown files into the knowledge base folder for automatic indexing.

**Architecture:** A new `NotesImporter` utility handles file picking (NSOpenPanel) and file copying with duplicate detection. The SettingsView gets an "Import Notes" button in the KB section. After import, the existing KB auto-re-indexes.

**Tech Stack:** Swift 6.2, SwiftUI, AppKit (NSOpenPanel), FileManager

---

## Task 1: NotesImporter Utility

**Files:**
- Create: `OpenOats/Sources/OpenOats/Intelligence/NotesImporter.swift`

**Step 1: Create `NotesImporter.swift`**

```swift
import AppKit
import Foundation

/// Imports .md and .txt files into the knowledge base folder.
enum NotesImporter {

    struct ImportResult {
        let importedCount: Int
        let skippedCount: Int
        let errors: [String]
    }

    /// Show a file picker and import selected files into the KB folder.
    /// Returns nil if the user cancelled the picker.
    @MainActor
    static func importViaPanel(kbFolderPath: String) -> ImportResult? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.plainText]
        panel.message = "Select Granola notes (.md, .txt) or a folder containing them"

        guard panel.runModal() == .OK else { return nil }

        let urls = panel.urls
        guard !urls.isEmpty else { return nil }

        let kbURL = URL(fileURLWithPath: kbFolderPath)
        return importFiles(from: urls, to: kbURL)
    }

    /// Copy files into the KB folder. If a URL is a directory, collects all .md/.txt inside it.
    static func importFiles(from urls: [URL], to kbFolder: URL) -> ImportResult {
        let fm = FileManager.default

        // Ensure KB folder exists
        try? fm.createDirectory(at: kbFolder, withIntermediateDirectories: true)

        // Collect all .md/.txt files
        var sourceFiles: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        let ext = fileURL.pathExtension.lowercased()
                        if ext == "md" || ext == "txt" {
                            sourceFiles.append(fileURL)
                        }
                    }
                }
            } else {
                let ext = url.pathExtension.lowercased()
                if ext == "md" || ext == "txt" {
                    sourceFiles.append(url)
                }
            }
        }

        var imported = 0
        var skipped = 0
        var errors: [String] = []

        for file in sourceFiles {
            let destURL = uniqueDestination(for: file.lastPathComponent, in: kbFolder)
            do {
                try fm.copyItem(at: file, to: destURL)
                imported += 1
            } catch {
                errors.append("\(file.lastPathComponent): \(error.localizedDescription)")
                skipped += 1
            }
        }

        return ImportResult(importedCount: imported, skippedCount: skipped, errors: errors)
    }

    /// Generate a unique filename if one already exists in the destination.
    private static func uniqueDestination(for filename: String, in folder: URL) -> URL {
        let fm = FileManager.default
        let dest = folder.appendingPathComponent(filename)
        if !fm.fileExists(atPath: dest.path) { return dest }

        let stem = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        let timestamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let newName = "\(stem)-\(timestamp).\(ext)"
        return folder.appendingPathComponent(newName)
    }
}
```

**Step 2: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | grep -E "(error:|Build complete)"`
Expected: `Build complete!`

**Step 3: Commit**

```bash
git add OpenOats/Sources/OpenOats/Intelligence/NotesImporter.swift
git commit -m "feat: add NotesImporter utility for importing notes into KB"
```

---

## Task 2: Add "Import Notes" Button to SettingsView

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Views/SettingsView.swift`

**Step 1: Add import button and state**

In `SettingsView`, add a `@State` property for showing the import result:

```swift
@State private var importStatus = ""
```

In the `Section("Knowledge Base")` block, after the existing "Choose..." button's closing `}` (around line 67), add:

```swift
                if !settings.kbFolderPath.isEmpty {
                    HStack {
                        Button("Import Notes...") {
                            importNotes()
                        }
                        .font(.system(size: 12))

                        if !importStatus.isEmpty {
                            Text(importStatus)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text("Import exported Granola or other Markdown notes into your knowledge base folder.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
```

**Step 2: Add the `importNotes()` function**

Add alongside the existing `chooseKBFolder()` function:

```swift
    private func importNotes() {
        importStatus = ""
        guard let result = NotesImporter.importViaPanel(kbFolderPath: settings.kbFolderPath) else {
            return // user cancelled
        }

        if result.importedCount > 0 {
            importStatus = "Imported \(result.importedCount) note\(result.importedCount == 1 ? "" : "s")"
        } else if result.errors.isEmpty {
            importStatus = "No .md or .txt files found"
        } else {
            importStatus = "Import failed: \(result.errors.first ?? "unknown error")"
        }
    }
```

**Step 3: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | grep -E "(error:|Build complete)"`
Expected: `Build complete!`

**Step 4: Manual test**

1. Build and install: `SKIP_SIGN=1 ./scripts/build_swift_app.sh` (or run debug binary directly)
2. Open Settings → Knowledge Base
3. Set a KB folder if not already set
4. Click "Import Notes..."
5. Select some .md files or a folder
6. Verify: files appear in the KB folder, status shows "Imported N notes"
7. Verify: KB re-indexes automatically (indexing progress appears)

**Step 5: Commit**

```bash
git add OpenOats/Sources/OpenOats/Views/SettingsView.swift
git commit -m "feat: add Import Notes button to SettingsView KB section"
```
