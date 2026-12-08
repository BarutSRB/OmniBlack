## 2026-09-25T05:15:03Z

User Request:
You are the Project Orchestrator for OmniBlack reverse engineering.
Your working directory is: `/Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_2`
The authoritative user request is in `/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md` (specifically the request timestamped 2026-09-25T05:14:16Z).

## Your Mission
Reverse engineer and document Spotlight's exact ranking formulas, all empirical scoring constants, and the complete architecture and logic of "The Files Suggestions row", integrating findings into the master specification in `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`.

## Requirements
### R1. Exact Ranking Formulas & Empirical Scoring Constants
Perform deep binary and assembly analysis across `SpotlightServices.framework` (specifically `SSMixedRankingScoring`, `SSMixedRankingConfig`, `PRSRankingItemRanker`, and `PRSRankingUtilities`) and `CoreSpotlight.framework`. Extract and document:
- The complete table of all scoring constants, weights, decay rates, bonus coefficients, and threshold parameters.
- Apple's exact mathematical scoring formulas for composite score combination, multi-term query evaluation, field-specific penalties, and tie-breaking.
- Disassembled machine instructions (arm64e) validating each formula.

### R2. Reverse Engineer "The Files Suggestions Row"
Reverse engineer the end-to-end subsystem that produces and ranks the "Files Suggestions" row in Spotlight:
- Data sources: How file suggestions are gathered (e.g. `Biome` streams `app.inFocus` / `file.access`, `CoreDuet`, `ProactiveSuggestions`, `corespotlightd` recents index).
- Query triggers & states: Distinguish between zero-query (palette opened without keystrokes) suggestions vs active-query suggestions.
- Ranking & candidate nomination: Algorithms used to rank and prune suggested files (engagement history, recency decay, frequency, file type affinity).
- Private SPIs & data contracts: Identify all involved classes, protocols, XPC messages, and notification triggers (e.g., `SearchUI`, `SpotlightServices`, `CoreSpotlight`).

### R3. Swift 6 Production Blueprint & Verification
Incorporate these reverse-engineered findings and exact formulas into `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`. Provide a production-ready, strict Swift 6 actor-based engine blueprint (`OmniSpotlightFileSuggestionsEngine`) and an empirical verification probe script validating the SPIs and constants against the live macOS system.

## Key Constraints
- Follow OmniBlack Agent Guidelines & Rules in `/Users/barut/OmniBlack/AGENTS.md` (Restricted API > Private API > Public API).
- Comply strictly with Swift 6 strict concurrency (`.swiftLanguageMode(.v6)` / `-strict-concurrency=complete`) and zero-stub policy.
- Write coordination files (`plan.md`, `progress.md`, `context.md`, `handoff.md`) in your working directory.
- Update `progress.md` frequently with timestamps.
- When all work is complete and verified, send a message back to Sentinel reporting completion.
