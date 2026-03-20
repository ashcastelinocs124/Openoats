# Granola Notes Import Feature — Design

**Date:** 2026-03-20
**Status:** Approved

## Goal

Add an "Import Notes" button to Openola that lets users select exported Granola Markdown files (or any .md/.txt files) and copy them into the knowledge base folder for automatic indexing.

## UX Flow

1. User clicks **"Import Notes"** (in Settings KB section or main window header)
2. macOS `NSOpenPanel` opens — user selects .md files or a folder containing them
3. Openola copies selected files into the configured KB folder
4. If no KB folder is set, prompt user to configure one first
5. KB auto-re-indexes after import
6. Status message: "Imported N notes into knowledge base"

## File Handling

- **Copy, don't move** — originals stay intact
- **Duplicate detection** — if filename exists in KB folder, append timestamp suffix (e.g. `notes-20260320-143052.md`)
- **Preserve filenames** — KB source attribution uses filenames, so keep them meaningful
- **Supported formats** — `.md` and `.txt` files (same as existing KB)

## UI Placement

- Primary: **"Import Notes"** button in SettingsView, Knowledge Base section
- Secondary: small import icon button in the main window header area

## Architecture

### New Files
- `OpenOats/Sources/OpenOats/Intelligence/NotesImporter.swift` — handles file picker, copy logic, duplicate detection

### Modified Files
- `OpenOats/Sources/OpenOats/Views/SettingsView.swift` — add Import Notes button in KB section
- `OpenOats/Sources/OpenOats/Views/ContentView.swift` — add import icon in header (optional)

### What Stays Untouched
- `KnowledgeBase.swift` — already indexes .md/.txt from the KB folder
- Embedding, search, suggestion pipelines — no changes needed
- `AppSettings.swift` — no new settings required

## Edge Cases

| Scenario | Behavior |
|---|---|
| No KB folder configured | Show alert: "Set a knowledge base folder in Settings first" |
| Selected folder has no .md/.txt files | Show alert: "No Markdown or text files found" |
| Filename collision | Append timestamp: `filename-20260320-143052.md` |
| Large import (100+ files) | Show progress: "Importing... 45/120" |
| Permission denied on KB folder | Show error with path |
