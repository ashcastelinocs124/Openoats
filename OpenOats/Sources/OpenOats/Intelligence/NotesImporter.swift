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
