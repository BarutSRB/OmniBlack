# Dispatch: Explorer Survey Apps

## 2026-09-24T22:26:17Z
Reverse engineer macOS Spotlight's Applications Tab:
1. Application discovery & indexing pipeline across macOS directories.
2. Bundle metadata extraction (Info.plist, CFBundleIdentifier, localized names via InfoPlist.strings, alternate display names, URL schemes).
3. Indexing lifecycle and cache invalidation (FSEvents, LaunchServices notifications).
4. Launch tracking & frecency signals (CoreDuet `_DKKnowledgeStore`, `_DKEventStream`, KnowledgeStore/Biome streams `app.inFocus`/`app.launched`, SpotlightServices).
5. Restricted & Private APIs prioritizing OmniBlack's API Selection Hierarchy: Restricted API (1st) > Private API (2nd) > Public API (Avoid).
6. Tool usage: Use local binary inspection tools (otool, nm, strings, plutil, class-dump / objc runtimes, Ghidra if available) and filesystem inspection to verify exact details on macOS.

## Authoritative User Request
/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md

## Deliverable
Write your comprehensive evidence-backed report to:
`/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_apps/handoff.md`

