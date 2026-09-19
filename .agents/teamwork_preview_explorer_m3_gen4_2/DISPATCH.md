# Task Assignment: Milestone M3 Explorer 2 (ConfigWatcher & Live Hot-Reloading)

## Context
You are an Explorer subagent for OmniBlack Milestone M3 (Declarative TOML Configuration Engine & Live Hot-Reloading - R3).
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.

## Mission
Investigate and design `ConfigWatcher.swift` for event-driven, zero-overhead file monitoring and hot-reloading:
1. Monitored location: `~/.config/omniblack/config.toml` (expand tilde, ensure parent directory creation or graceful handling if file doesn't exist initially).
2. GCD `DispatchSourceFileSystemObject` implementation details:
   - Handling `VNODE_WRITE`, `VNODE_EXTEND`, `VNODE_ATTRIB`.
   - Handling atomic editor save patterns (vim, neovim, emacs, VS Code): `VNODE_DELETE`, `VNODE_RENAME`, `VNODE_REVOKE` where the inode changes and the dispatch source file descriptor must be cancelled and re-created on the new file.
3. Debouncing: 100ms debounce using `DispatchWorkItem` or cooperative cancellation to avoid thrashing on multi-event writes.
4. Asynchronous reload pipeline:
   - Read file bytes, parse TOML asynchronously on a background queue.
   - If parsing succeeds, dispatch to `@MainActor` to update `HardwareBorderManager` (border width, colors, radius) and `LiveWindowManager` / `DwindleLayoutEngine` (gaps, split ratio).
   - If parsing fails, log error diagnostics without crashing or affecting the running window manager state.
5. Check `Sources/omniblackd/main.swift` to see how `ConfigWatcher` should be initialized and hooked into the daemon lifecycle.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_2/handoff.md` and send a message when done.

## 2026-09-19T02:22:27Z
You are teamwork_preview_explorer_m3_gen4_2. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_2.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_2/DISPATCH.md, the master requirements at /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically Milestone R3), and AGENTS.md.
Investigate and design ConfigWatcher.swift: location ~/.config/omniblack/config.toml, GCD DispatchSourceFileSystemObject monitoring, handling atomic editor writes (VNODE_DELETE, VNODE_RENAME, VNODE_WRITE), 100ms debouncing, asynchronous reload pipeline, and live updates to HardwareBorderManager and LiveWindowManager without crashing or restarting the daemon.
Write your findings to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_2/handoff.md and report back via send_message.

