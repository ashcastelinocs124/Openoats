# Project Folders for Meetings — Design

**Date:** 2026-03-20
**Status:** Approved

## Goal

Let users organize meetings by project (e.g. "CS 410", "Startup", "Research"). Each project is a subfolder inside the existing notes/KB directory. When starting a meeting, the user picks a project. That project's subfolder becomes the scoped knowledge base for suggestions, and the transcript/recording save into it.

## UX Flow

1. **Create projects** — in Settings, user adds project names (e.g. "CS 410"). Each creates a subfolder in the notes directory.
2. **Pick project at session start** — when clicking Start, a picker appears: "Which project?" with all projects + "None — use all".
3. **During meeting** — KB indexes ONLY the selected project's subfolder for suggestions.
4. **After meeting** — transcript and recording save into that project's subfolder. Session is tagged with the project name.

## Data Model

- Projects are just subfolder names stored in `AppSettings.projects: [String]`
- Active project stored in `AppSettings.activeProject: String?` (nil = no project = use full KB)
- On disk: `~/Documents/Openola/<ProjectName>/` contains notes, transcripts, recordings for that project

## Components Changed

| Component | Change |
|---|---|
| `AppSettings` | Add `projects: [String]`, `activeProject: String?` |
| `KnowledgeBase` | When `activeProject` is set, index `notesFolderPath/<project>/` instead of `kbFolderPath` |
| `ContentView` | Show project picker before/when starting session |
| `TranscriptLogger` | Save transcript to project subfolder when active |
| `AudioRecorder` | Save recording to project subfolder when active |
| `SessionStore` / `SessionIndex` | Add `project: String?` field to tag sessions |
| `SettingsView` | Section to create/rename/delete project folders |
| `NotesView` | Filter sessions by project in sidebar |

## "None" Fallback

If user picks "None" or no project exists, everything works exactly like today — full KB folder indexed, recordings save to root notes folder.

## Edge Cases

| Scenario | Behavior |
|---|---|
| No projects created | No picker shown, works like today |
| Project folder deleted on disk | Show warning, fall back to "None" |
| Switch project mid-session | Not supported — project is locked at session start |
| Import notes to project | Import goes to active project's subfolder (or root if none) |
