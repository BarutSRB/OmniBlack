# Progress — Survey 12.2: SkyLight Transactions, Transforms, Layer Ordering, Universal Owner

- **Last visited**: 2026-09-22T13:28:40Z
- **Current Status**: Complete. Deliverables written to `analysis.md` and `handoff.md`.
- **Completed**:
  - Reverse engineered `SLSTransaction` lifecycle, wire serialization (LEB128 packed64, UUIDs, 48B matrix), batching semantics, and atomicity guarantees.
  - Formulated full coordinate transform mathematics: Absolute Semantics ($Screen \to Surface$, $T \times S$) and resting transform invariant $T(-fx, -fy) \neq \mathbf{I}$.
  - Documented window layer ordering (`SLSOrderOp`, 18 system levels) and movement groups.
  - Reverse engineered Universal Owner security model: Barrier A (audit token entitlement check `com.apple.private.skylight.universal-owner`) and Barrier B (`connection_holds_rights_on_window` bit 25 check).
  - Empirically observed and captured WindowServer system logs on macOS 27.2 proving the 1002 (unentitled) vs 1000 (exclusivity collision against Dock.app PID 1387) behaviors.
  - Produced 39-item Features Discovered table and 14-item Edge Cases table.
  - Written `analysis.md` (specification report) and `handoff.md` (5-component handoff report).
