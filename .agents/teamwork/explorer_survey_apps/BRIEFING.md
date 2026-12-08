# BRIEFING — 2026-09-24T22:35:00Z

## Mission
Reverse engineer macOS Spotlight's Applications Tab: discovery & indexing pipeline, bundle metadata extraction, indexing lifecycle & cache invalidation, launch tracking & frecency signals (CoreDuet/Biome/SpotlightServices), prioritizing Restricted > Private > Public APIs for a 1:1 Swift implementation.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigator, reverse_engineer, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_apps
- Original parent: b2e1efc2-24b2-4031-8855-7e6411467bbd
- Milestone: Spotlight Applications Tab Reverse Engineering

## 🔒 Key Constraints
- Read-only investigation — do NOT implement production code
- Adhere strictly to OmniBlack's API Selection Hierarchy: Restricted API (1st) > Private API (2nd) > Public API (Avoid)
- All files written must be strictly in /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_apps/ (never in source folders, never AGENTS.md or GEMINI.md)
- Zero stubs policy in final recommendations

## Current Parent
- Conversation ID: b2e1efc2-24b2-4031-8855-7e6411467bbd
- Updated: 2026-09-24T22:35:00Z

## Investigation State
- **Explored paths**:
  - `Spotlight.framework` (`SPAppManager`, `SPApp`, `SPApplicationQuery`, `SPApplicationQueryResult`)
  - `SpotlightServices.framework` (`SSApplicationManager`, `SSAppInFocus`, `PRSCoreDuet`, `PRSRankingItem`, `PRSRankingItemRanker`, `PRSRankingUtilities`, `SSFuzzyMatchScoring`, `SSTermMatchResult`)
  - `LaunchServices` (`LSApplicationRecord`, `LSApplicationWorkspace`, `LSBundleRecord`, `_LSLocalizedStringRecord`, `_LSCopyAllApplicationURLs`)
  - `CoreDuet.framework` (`_DKKnowledgeStore`, `_DKSystemEventStreams`, `_DKEventQuery`, `com.apple.coreduetd.knowledge`)
  - `BiomeStreams.framework` & filesystem stream storage (`BMAppInFocus`, `SEGB` binary frame store at `~/Library/Biome/streams/restricted/App.InFocus/local/`)
- **Key findings**:
  - `SPAppManager` watches 7 distinct roots via `DISPATCH_SOURCE_TYPE_VNODE` with mask `0x27` (`NOTE_DELETE|NOTE_WRITE|NOTE_EXTEND|NOTE_RENAME`) debounced via `_rescanCoalescer`.
  - `SPApplicationQuery` maintains in-memory fast-path dictionary (`appToFastPathMapping`) for sub-millisecond search before falling back to CoreSpotlight.
  - `LSApplicationRecord` lazily provides all localized display names via private `_LSLocalizedStringRecord` across 45+ locales, alternate names via `infoDictionary[CFBundleAlternateNames]`, and URL schemes via `claimRecords`.
  - Launch tracking ground truth is maintained by Biome in `SEGB` ring buffers (`BMAppInFocus` protobuf format with timestamp, starting flag, and bundleID) readable directly by the user session.
  - Spotlight frecency uses `PRSRankingUtilities` 4-tier exponential time decay bins (day: 86400s, week: 604800s, month: 2592000s, year: 31536000s) + Dock app residency bonus.
- **Unexplored areas**: None. All core requirements investigated and verified with live binaries.

## Key Decisions Made
- Prioritize Restricted / Private APIs for Swift architecture: Vnode root watches + LSApplicationWorkspace notifications for indexing lifecycle; Biome SEGB stream reading + CoreDuet for launch signals; `LSApplicationRecord` + `_LSLocalizedStringRecord` for metadata.

## Artifact Index
- handoff.md — Final 5-component comprehensive handoff report
- progress.md — Liveness heartbeat and milestone tracking
- BRIEFING.md — Situational awareness working memory
