## 2026-09-19T02:47:26Z

You are teamwork_preview_worker_m3_r2_gen4. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_r2_gen4.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_r2_gen4/DISPATCH.md, /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md, and AGENTS.md.
Also read the complete remediation blueprint in /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r2_gen4/handoff.md.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Implement:
1. Fix file descriptor lifecycle in Sources/OmniCore/ConfigWatcher.swift (delegate close(fd) exclusively to cancel handlers, remove synchronous close when source != nil, remove self mutations from cancel handlers, synchronize debounceWorkItem under self.lock).
2. Fix hex character set in isNumberPart, bracket tokenization / nested inline arrays, string escaping in serialize(), underscore adjacent to decimal/exponent validation, and bare inf/nan keywords in Sources/OmniCore/OmniConfig.swift.
3. Fix rule set replacement in Sources/omniblackd/main.swift.
4. Ensure let initial in Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift and update oracles in Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift.
5. Verify with swift test, swift build --build-tests -Xswiftc -warnings-as-errors, and swift build -c release.

Write your report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_r2_gen4/handoff.md and report back via send_message.
