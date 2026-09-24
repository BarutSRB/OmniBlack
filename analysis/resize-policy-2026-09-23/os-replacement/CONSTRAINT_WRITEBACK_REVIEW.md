# AppKit layout-to-window writeback patch candidate

Read-only trace, 2026-09-23. No process attachment, process-memory write, application modification or installed-system write. Parent observed native100x205 after an external100x100 request to unchanged Commander One with the alternate OS cache; this trace identifies a concrete remaining writer but does not prove the numeric205 source by itself.

## Candidate

Within `-[NSWindow(NSConstraintBasedLayoutInternal) _changeWindowFrameFromConstraintsIfNecessary]`, NOP only the BL at unslid0x1875aa49c to the `_fromConstraintsSetWindowFrame:` Objective-C selector stub0x18804ef90.

- AppKit UUID96B08568-0412-377C-8DA9-42921276CC5D.
- `.01` cache UUID50ADF859-893C-3873-8856-DCC96E771685.
- File offset0x71aa49c, 16KB code page7274.
- Original instruction0x942a92bd, little-endian bytesbd922a94.
- Diagnostic replacement0xd503201f, bytes1f2003d5.

No surrounding instructions need changing. Existing offline cache machinery must validate exact identity/opcode and rehash the affected code page; this note performs no patch itself.

## Reachable owner and instruction liveness

The caller starts at0x1875aa378. It exits while the window frame is animating or there are no root resize constraints. Otherwise it optimizes the border view's layout engine, reads the border's `nsis_frame`, converts its size, and compares that size with the two root resize-constraint constants.

When they differ it updates those constants, obtains the window anchor point in native and engine coordinates, and calls `_fromConstraintsSetWindowFrame:` using:

- x0=self (NSWindow).
- d0/d1=anchor-adjusted requested origin.
- d2/d3=solver-derived border dimensions held in d8/d9.

The call returns void and its result is not read. The following instruction0x1875aa4a0 resets x0=self, then calls `_inLiveResize`; the subsequent conditional consumes that new return value. Floating-point registers and condition flags from the skipped callee are not used as results. The epilogue restores preserved registers normally.

The target method at0x1875a9504 compares the proposed frame with current frame, and if changed calls `disableScreenUpdatesUntilFlush` followed by normal `setFrame:display:NO`. Suppressing this one call suppresses the solver-to-window feedback without bypassing the original WM receiver's native setters, engine optimization, child layout or subsequent tiling-constraint refresh.

Evidence: `constraint-window.txt`, `constraint-selectors.txt`, `constraint-writeback-patchsite.txt`. Selectors were resolved using a separate own-process read-only helper; all disassembly was file-target LLDB.

## Distinct initial validator remains

`_validateSizeUsingConstraints:` at0x1875a91cc is a separate path. It updates constraints, uses a temporary root-constraint modification to ask the solver for size, and writes `borderView.nsis_frame.size` through the caller-provided CGSize pointer (store0x1875a92bc or nested block0x1875a9404). Skipping post-layout writeback does not suppress this initial validator.

`_refreshWindowResizeConstraintsWithSize:` at0x1875a8c9c gives the window's requested width/height constraints priority500: constant0x43fa0000 loaded at0x1875a8dd0 and passed to both priority setters. Required child constraints can therefore dominate the requested size. A separate optional feature adds min/max inequalities. This explains a plausible owner relationship; it is not a measured attribution of Commander205 to one exact constraint.

## Experiment boundary

This single-call patch is a valid causal experiment, not a promised fix. It still lets the caller copy the solver size into the root resize-constraint constants before the skipped call. Initial validation, explicit app setFrame calls, or other native owner paths can still change the frame. Verify native/AX dimensions, fresh WindowServer dimensions, child layout/redraw and correlated response independently after relaunch with the offline variant.

The diagnostic patch also affects ordinary constraint-driven window resizing for every window loading that altered AppKit image, not only external WM requests. A successful Commander100x100 run would establish this mechanism's causality and feasibility; it would not establish production semantics for auto-sizing windows/dialogs. No whole-method return, disabled Auto Layout, cached-frame spoofing or app-specific patch is proposed.
