# BRIEFING — 2026-09-24T22:36:00Z

## Mission
Reverse engineer macOS Spotlight's Files Tab (pipeline, indexing, categories, exclusion, APIs).

## 🔒 My Identity
- Archetype: explorer
- Roles: Spotlight Files Tab Specialist, reverse engineering, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files
- Original parent: b2e1efc2-24b2-4031-8855-7e6411467bbd
- Milestone: Spotlight Files Tab Reverse Engineering

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Adhere strictly to OmniBlack's API Selection Hierarchy: Restricted API (1st) > Private API (2nd) > Public API (Avoid)
- Write only to /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files
- Communicate results via send_message to parent (b2e1efc2-24b2-4031-8855-7e6411467bbd)

## Current Parent
- Conversation ID: b2e1efc2-24b2-4031-8855-7e6411467bbd
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework`
  - `/System/Library/PrivateFrameworks/SpotlightIndex.framework`
  - `/System/Library/Frameworks/CoreSpotlight.framework`
  - `/System/Library/PrivateFrameworks/SpotlightServices.framework`
  - LaunchDaemons & LaunchAgents for `mds`, `mds_stores`, `corespotlightd`, `mdwrite`
- **Key findings**:
  - Reverse engineered `CSFilesSearchQuery` and `CSFilesSearchQueryContext` private SPIs.
  - Discovered query flags bitmask (`0x200000` for `includeMDResults`, `0x80` for `fsOnly`) and XPC serialization schema.
  - Verified sub-microsecond APFS path resolution from `<OID>-<fsid>` using Darwin `fsgetpath` syscall.
  - Uncovered internal `_kMDItemGroupId` enum (Groups 1-16, 20-22) and full predicate taxonomy in `MDPredicate.plist`.
  - Dissected `MDSDiskStore+Exclusions.m`, `VolumeConfiguration.plist`, APFS group sync, and `.metadata_never_index`.
- **Unexplored areas**: None for Files Tab survey scope. All required topics investigated and verified.

## Key Decisions Made
- Selected `CSFilesSearchQuery` + `CSFilesSearchQueryContext` + Darwin `fsgetpath` as primary Tier 2 Private SPI implementation matching OmniBlack's priority hierarchy.
- Documented Tier 1 Restricted Mach services (`com.apple.metadata.mds`, `com.apple.metadata.mds.index`, `com.apple.spotlight.SearchAgent`) and required entitlements.

## Artifact Index
- DISPATCH.md — Task dispatch
- BRIEFING.md — Persistent memory
- progress.md — Liveness heartbeat and status
- handoff.md — Final deliverable report
