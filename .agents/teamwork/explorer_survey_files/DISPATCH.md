# Dispatch: Explorer Survey Files

## Working Directory
/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files

## Mission
Reverse engineer macOS Spotlight's Files Tab:
1. Spotlight file search pipeline: MDQuery, MDItem, SpotlightIndex, `mds` daemon Mach service / IPC protocols (`com.apple.metadata.mds`, `com.apple.metadata.mdwrite`).
2. Fast filename indexing vs content indexing: inverted index structures, attributes in `.Spotlight-V100`, attribute stores, raw file indexing vs content extraction importers.
3. Category classification: Exact mapping of categories (Applications, Documents, Images, Developer, PDF, Folders, Audio, Video, System Preferences / Settings, Presentations, Spreadsheets, Archives) to UTIs, MIME types, extensions, and `kMDItemContentType` / `kMDItemContentTypeTree`.
4. File exclusion and privacy rules: `/.Spotlight-V100/VolumeConfiguration.plist`, `com.apple.metadata:kMDItemUserTags`, `.metadata_never_index`, `Prevent indexing` privacy list in System Settings, permission gating (TCC, sandbox, SIP).
5. Restricted & Private APIs prioritizing OmniBlack's API Selection Hierarchy: Restricted API (1st) > Private API (2nd) > Public API (Avoid).
6. Tool usage: Use local binary inspection tools (otool, nm, mdls, mdimport, mdfind, strings, class-dump / objc runtimes, Ghidra if available) and filesystem inspection to verify exact details on macOS.

## Authoritative User Request
/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md

## Deliverable
Write your comprehensive evidence-backed report to:
`/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files/handoff.md`

## 2026-09-24T22:26:17Z
You are Explorer 2 (Spotlight Files Tab Specialist).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files
Read your dispatch at: /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files/DISPATCH.md
Read the authoritative user request at: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md

Your mission:
Reverse engineer macOS Spotlight's Files Tab:
1. Spotlight file search pipeline: MDQuery, MDItem, SpotlightIndex, mds daemon Mach service / IPC protocols (com.apple.metadata.mds, com.apple.metadata.mdwrite).
2. Fast filename indexing vs content indexing: inverted index structures, attributes in /.Spotlight-V100, attribute stores, raw file indexing vs content extraction importers (mdimport, Spotlight importers).
3. Category classification: Exact mapping of categories (Applications, Documents, Images, Developer, PDF, Folders, Audio, Video, System Preferences / Settings, Presentations, Spreadsheets, Archives) to UTIs, MIME types, extensions, and kMDItemContentType / kMDItemContentTypeTree. Inspect Spotlight's category definitions in system bundles/frameworks.
4. File exclusion and privacy rules: /.Spotlight-V100/VolumeConfiguration.plist, com.apple.metadata:kMDItemUserTags, .metadata_never_index, "Prevent indexing" privacy list in System Settings (TCC, sandbox, SIP, user exclusion).
5. Priority hierarchy: Adhere strictly to OmniBlack's API Selection Hierarchy: Restricted API (1st Choice) > Private API (2nd Choice) > Public API (Avoid). Identify restricted/private APIs for querying mds directly or via Metadata.framework / CoreSpotlight SPIs.
6. Local inspection: Run local tools (mdfind, mdls, mdimport, otool, nm, strings, inspecting /System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework, /System/Library/PrivateFrameworks/SpotlightServices.framework, /System/Library/Frameworks/CoreSpotlight.framework, mds binaries).

Deliverable:
Write a comprehensive, evidence-backed report with verified findings, schemas, UTI taxonomies, and IPC protocols to:
/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files/handoff.md
Update your progress.md periodically with your liveness heartbeat. When done, write handoff.md and send a message with your completion report.
