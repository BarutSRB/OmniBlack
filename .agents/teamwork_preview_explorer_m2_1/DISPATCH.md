# DISPATCH — 2026-09-18T11:32:00Z

## Target
`teamwork_preview_explorer_m2_1`

## Objective
Technical exploration and detailed C API design for Milestone 2 (Requirement R3):
1. Review `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_2/survey_gestures.md`.
2. Inspect `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`.
3. Formulate exact C structures (`OmniTouchContact`), callback types (`OmniTouchFrameCallback`), and listener lifecycle functions (`OmniBridge_CreateTouchListener`, `OmniBridge_StartTouchListener`, `OmniBridge_StopTouchListener`, `OmniBridge_DestroyTouchListener`).
4. Detail the dynamic `dlopen` of `/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport`, symbol resolution (`MTDeviceCreateDefault`, `MTRegisterContactFrameCallbackWithRefcon`, `MTDeviceStart`, `MTDeviceStop`, `MTDeviceIsRunning`), and mock/injection hooks for unit testing on headless/CI environments.
5. Provide exact drop-in C code and memory safety proofs.
Write report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_1/c_bridge_plan.md` and `handoff.md`.
