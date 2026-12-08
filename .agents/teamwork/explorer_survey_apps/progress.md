# Progress: Explorer Survey Apps

Last visited: 2026-09-24T22:34:00Z
Status: In progress - synthesis & report generation

## Current Objective
Synthesizing reverse engineering findings and writing comprehensive handoff report:
1. Application discovery & indexing pipeline (SPAppManager vnode watches, LaunchServices, search roots)
2. Bundle metadata extraction & localized names (_LSLocalizedStringRecord, CFBundleAlternateNames, claims)
3. Indexing lifecycle & cache invalidation (Vnode bitmask 0x27, LSApplicationWorkspaceObserver, rescan coalescer)
4. Launch tracking & frecency signals (CoreDuet XPC service, Biome SEGB protobuf stream, PRSRankingUtilities bins, SSFuzzyMatchScoring)
5. Restricted / Private SPI identification adhering to OmniBlack priority hierarchy

## Milestones
- [x] Initial setup, briefing, environment inspection (macOS 27.2 arm64)
- [x] 1. Reverse engineer application discovery & indexing pipeline (Spotlight SPAppManager vs LaunchServices)
- [x] 2. Reverse engineer bundle metadata extraction (Info.plist, _LSLocalizedStringRecord, schemes, alternate names)
- [x] 3. Reverse engineer cache invalidation & lifecycle (Vnode watches NOTE_DELETE|WRITE|EXTEND|RENAME, LS notifications)
- [x] 4. Reverse engineer launch tracking & frecency signals (_DKKnowledgeStore, Biome SEGB decoding, PRSRankingUtilities)
- [x] 5. Map restricted vs private vs public APIs according to OmniBlack hierarchy
- [ ] 6. Synthesize findings and write handoff.md
- [ ] 7. Notify parent orchestrator
