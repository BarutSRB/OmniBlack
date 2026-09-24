## 2026-09-22T05:08:04Z

Explore the JSON-RPC socket server and IPC routing in Sources/OmniCore/IPCSocketServer.swift and Sources/OmniCore/LiveWindowManager.swift for Milestone M4:
1. Examine IPCSocketServer.swift: Inspect message frame parsing, JSON-RPC method dispatch, request/response models, and error handling.
2. Enumerate existing methods and determine how to implement the required M4 JSON-RPC methods:
   - `toggle_special_workspace` (args: name: String?) -> routes to `LiveWindowManager.toggleSpecialWorkspace`
   - `move_to_workspace` (args: wid: WindowID?, workspace: String) -> routes to `LiveWindowManager.moveToSpecialWorkspace` or regular workspace
   - `split_ratio` (args: delta: Double or ratio: Double) -> routes to `LiveWindowManager.adjustSplitRatio` / `DwindleTree.adjustSplitRatio`
   - `add_rule` (args: ruleString: String or structured rule) -> routes to `WindowRuleV2Engine.addRule`
   - `get_rules` -> returns active rules v2 list
   - `set_animation_style` (args: style: String) -> updates default animation style
   - `focus_column` (args: direction: String "left"|"right") -> routes to `NiriLayoutEngine` / `LiveWindowManager`
   - `move_column` (args: direction: String "left"|"right") -> routes to `NiriLayoutEngine`
   - `consume_window` (args: direction: String "left"|"right") -> routes to `NiriLayoutEngine.consumeWindow`
   - `expel_window` (args: direction: String "left"|"right") -> routes to `NiriLayoutEngine.expelWindow`
   - `set_column_width` (args: width: String "1/3"|"1/2"|"2/3"|"1/1") -> routes to `NiriLayoutEngine`
   - `set_layout` (args: layout: String "dwindle"|"ribbon") -> switches layout mode in `LiveWindowManager`
3. Check `DwindleTree.swift` and `LiveWindowManager.swift` for `adjustSplitRatio` implementation and confirm dynamic split ratio adjustment.
4. Formulate exact method signatures, request/response payload schemas, error codes, and thread-safety invariants.
5. Write your findings to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/analysis.md and handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/handoff.md.
6. Send a brief message to parent pointing to your handoff report.
