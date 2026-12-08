# Progress — Explorer Survey Files

Last visited: 2026-09-24T22:36:15Z
Status: Completed

## Current Task
Task complete. Handoff report delivered to `handoff.md`.

## Checklist
- [x] 1. Reverse engineer Spotlight file search pipeline (MDQuery, MDItem, SpotlightIndex, mds daemon Mach service / IPC protocols)
- [x] 2. Fast filename indexing vs content indexing: inverted index structures, attributes in /.Spotlight-V100, attribute stores, raw file indexing vs content extraction importers
- [x] 3. Category classification: Exact mapping of categories to UTIs, MIME types, extensions, kMDItemContentType / kMDItemContentTypeTree
- [x] 4. File exclusion and privacy rules: /.Spotlight-V100/VolumeConfiguration.plist, com.apple.metadata:kMDItemUserTags, .metadata_never_index, System Settings privacy list, permission gating
- [x] 5. Restricted & Private APIs prioritizing OmniBlack's API Selection Hierarchy (Restricted > Private > Public)
- [x] 6. Write comprehensive handoff.md report and notify parent coordinator via send_message
