# BRIEFING — 2026-09-25T05:28:30Z

## Mission
Reverse engineer the end-to-end subsystem that produces and ranks "The Files Suggestions row" in macOS Spotlight (Requirement R2) on macOS 27.2: data sources, zero-query vs active-query triggers, nomination/ranking formulas, and private SPIs/data contracts.

## 🔒 My Identity
- Archetype: Explorer
- Roles: Read-only reverse engineering, subsystem analysis, evidence chain synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_files_suggestions
- Original parent: 2d985eab-910a-4601-861a-1faabd0fd02c
- Milestone: Spotlight Reverse Engineering - Files Suggestions Subsystem (R2)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Strictly read-only exploration. Do NOT edit any source code or docs.
- Only write files inside working directory `/Users/barut/OmniBlack/.agents/teamwork/explorer_files_suggestions/`
- Communicate via `send_message` to parent `2d985eab-910a-4601-861a-1faabd0fd02c` upon completion

## Current Parent
- Conversation ID: 2d985eab-910a-4601-861a-1faabd0fd02c
- Updated: 2026-09-25T05:28:30Z

## Investigation State
- **Explored paths**:
  - `SpotlightServices.framework`, `SpotlightUIServices.framework`, `SearchUI.framework`, `CoreSpotlight.framework`, `SpotlightFoundation.framework`, `BiomeLibrary.framework`, `FileProvider.framework`
  - `~/Library/Biome/streams/restricted/App.DocumentInteraction/local/*` (SEGB binary ring buffers)
  - `~/Library/Application Support/Knowledge/knowledgeC.db`
  - Verbatim arm64e assembly disassembly in LLDB and live runtime ctypes/Swift introspection
- **Key findings**:
  - Zero-query trigger: `SPSearchQueryContext.queryKind == 12` activates `SPUISFilesBrowseSectionBuilder` (vs `14` for `SPUISAppBrowseSectionBuilder`). Section ID: `com.apple.spotlight.zkw.files`.
  - Zero-query recents bundle: `com.apple.spotlight.dec.zkw.recents` from Duet Expert Center.
  - UI Data contract: `SPUISFilesBrowseSectionBuilder` builds display style `3` (horizontal carousel) with 7 columns (`useWiderBrowseView = YES`) using `SearchUIHorizontallyScrollingSectionModel` and `SearchUIHorizontallyScrollingCardSectionRowModel`.
  - Result builder: `SPUISFileResultBuilder` creates thumbnail card sections badged with application icons via `SFAppIconImage`.
  - Ranking & Candidate generation: `SPCacheManager._createRecentsFromEngagedResults:maxCount:` takes up to 100 engaged items, deduplicates by topicId/OID, and prunes to top 7 items.
  - Recents queries: `FPRecentDocumentsQueryDescriptor` and `CSFilesSearchQuery` query `kMDItemLastUsedDate > 0` and `kMDItemFSContentChangeDate`.
- **Unexplored areas**:
  - None within scope of R2. Full end-to-end subsystem mapped and verified.

## Key Decisions Made
- Decompiled and validated all SPIs, methods, and assembly sequences using live macOS 27.2 system libraries.
- Verified exact bitmasks, query kinds, section IDs, and Biome stream structures.

## Artifact Index
- `DISPATCH.md` — Inbound request record
- `BRIEFING.md` — Situational awareness
- `progress.md` — Liveness and status heartbeat
- `handoff.md` — Final 5-component report
