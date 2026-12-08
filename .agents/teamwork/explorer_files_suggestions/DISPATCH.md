## 2026-09-25T05:16:21Z

You are an Explorer subagent (ID: explorer_files_suggestions) for the OmniBlack reverse engineering project.
Your working directory is: `/Users/barut/OmniBlack/.agents/teamwork/explorer_files_suggestions`

MANDATORY FIRST STEP: Read `/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md` (specifically request timestamped 2026-09-25T05:14:16Z) and `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`.

## Task Description
Fulfill Requirement R2 from ORIGINAL_REQUEST.md:
Reverse engineer the end-to-end subsystem that produces and ranks "The Files Suggestions row" in macOS Spotlight.

1. Data Sources:
   - Investigate how file suggestions are gathered on macOS 27.2:
     - Biome streams (e.g. `~/Library/Biome/streams/restricted/App.InFocus`, `file.access`, `Discoverability`, etc.)
     - `CoreDuet` / `_DKKnowledgeStore` interactions (or migration to Biome)
     - `ProactiveSuggestions` / `ProactiveHarvesting`
     - `corespotlightd` recents index and Spotlight recents queries (`kMDItemLastUsedDate`, `CSFilesSearchQuery`)
   - Document exact stream names, file paths, formats, and query queries.

2. Query Triggers & States:
   - Differentiate zero-query state (Spotlight palette opened with no text entered) vs active-query state (keystrokes typed).
   - How are file suggestion candidates triggered, refreshed, and cached?

3. Candidate Nomination & Ranking Logic:
   - Reverse engineer the nomination rules: engagement history, recency decay, frequency, file type affinity (UTIs, app associations).
   - How are results pruned and deduplicated before rendering?

4. Private SPIs & Data Contracts:
   - Identify classes, protocols, XPC messages, and notifications in `SearchUI.framework`, `SpotlightServices.framework`, and `CoreSpotlight.framework` handling file suggestions (e.g., `SearchUISectionModel`, `SPFilesResultSection`, `SSFileResultBuilder`, or equivalent).
   - Document method signatures and data structures.

## Constraints & Deliverables
- Strictly read-only exploration. Do NOT edit any source code or docs.
- Write your complete findings and handoff report to `/Users/barut/OmniBlack/.agents/teamwork/explorer_files_suggestions/handoff.md`.
- Keep `progress.md` updated during your work.
- When finished, send a message back to the orchestrator with the summary of findings and the path to your handoff report.
