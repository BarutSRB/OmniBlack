# Task Assignment: Milestone M3 Explorer 1 (TOML Configuration Data Model & Parser/Serializer)

## Context
You are an Explorer subagent for OmniBlack Milestone M3 (Declarative TOML Configuration Engine & Live Hot-Reloading - R3).
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.

## Mission
Investigate the existing configuration architecture and design a native Swift TOML parser and serializer for `OmniCore`:
1. Check what configuration structures currently exist in `Sources/OmniCore/Config/`, `Sources/omniblackd/`, etc.
2. Design data structures in `OmniConfig.swift`:
   - `[borders]`: `width`, `focused_color` / `active_color`, `unfocused_color` / `inactive_color`, `corner_radius`, `rim_width`.
   - `[dwindle]`: `default_split_ratio`, `min_aspect_ratio`, `outer_gaps`, `inner_gaps`.
   - `[rules]`: array or table of window rules matching `bundle_id`, `title_regex`, `floating`, `workspace`.
   - `[[hotkeys]]`: array of tables with `key`, `modifiers`, `action`, `args`.
3. Design a clean, dependency-free native Swift TOML parser and serializer supporting tables, arrays of tables, strings, numbers, booleans, arrays, comments, and whitespace, with clear syntax error reporting.
4. Verify Swift 6 strict concurrency compatibility (`Sendable`, immutable structs).
5. Document file paths, existing interfaces, and recommended implementation blueprint.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_1/handoff.md` and send a message when done.

## 2026-09-18T22:22:27Z
User Request: Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_1/DISPATCH.md, the master requirements at /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically Milestone R3), and AGENTS.md.
Investigate existing configuration structures, design data models in OmniConfig.swift ([borders], [dwindle], [rules], [[hotkeys]]), and design a clean, dependency-free native Swift TOML parser and serializer with syntax error reporting under Swift 6 strict concurrency.
Write your findings to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_1/handoff.md and report back via send_message.

