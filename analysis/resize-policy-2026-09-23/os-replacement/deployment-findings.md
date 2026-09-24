# OS framework/cache replacement deployment research and independent review

Date: 2026-09-23. Read-only host investigation; own tiny policy reader only. No global filesystem changes, boot settings changes, user app/service operations, installations, or reboots.

## Established result

Parent's offline replacement experiment is a real OS-image load path: the same unmodified `cache-reader` executable launched with `DYLD_SHARED_REGION=private` and `DYLD_SHARED_CACHE_DIR` reads original AppKit instructions in control and NOP instructions in policy. This supersedes the earlier own-process COW patch as the mechanism under test. It is not yet a systemwide cache installation or boot test.

## Independent prepare-cache.py review

Reviewed `/tmp/omniblack-os-replacement/prepare-cache.py`, cache-reader.m, and cache-load-results.json. No blocker for this exact diagnostic fixture.

- Checks exact subcache UUID, AppKit Mach-O UUID and target BL opcodes before modifications; rejects incompatible mapping or unexpected signature structure.
- Requires SHA-256/16KB code pages, an ad-hoc CodeDirectory, empty CMS if present, one CodeDirectory, codeLimit equal to signatureOffset; validates every code page before and after changes.
- Independently compared the current source and output bytes: same 131088384-byte size, exactly 40 changed bytes. Eight bytes are the two intended instructions at 0x6ec56e8 and 0x6ec57e0; the other 32 are page 7089's hash at 0x7cfb702–0x7cfb721. Both SHA-256 values match the saved manifest. No other cache bytes change.
- The generated file is separate; all other subcache paths are symlinks to the originals. This is sufficient for the controlled launch on this exact installed OS.
- Diagnostic limitations: Python assertions must remain enabled; cache UUIDs are deliberately retained, so they are not sufficient modified-image identity; the symlink set is not independent of OS updates; it is not an installer and performs no root ownership, atomic deployment, boot-manifest or trust-cache registration. An installer must instead verify the full saved SHA-256 set and preserve an independently recoverable original set.
- Reader observes instructions but prints `cache=unavailable` because that optional query symbol was unresolved. Instruction observation is still strong evidence for the selected image; no successful cache-path API query is claimed.

## Exact host observations

- macOS 27.2, build 26B5091g; kernel xnu-13432.40.162~92/RELEASE_ARM64_T6041; `/usr/lib/dyld` project dyld-27102.
- SIP disabled; authenticated root enabled; boot args `amfi_get_out_of_my_way=1 ipc_control_port_options=0`.
- Own read-only `csr_get_active_config` returns 0x6f. The APPLE_INTERNAL bit 0x10 is absent. Attempt to resolve libamfi's policy getter failed, so it gives no AMFI policy conclusion; successful alternate-cache launch is the better evidence.
- `kern.dyld_flags=1`; `vm.enforce_shared_cache_dir=0`.
- `/` is a sealed read-only APFS snapshot. The actual cache files reside on the separately mounted read-write Preboot volume under `/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/` (device 16777231), owned by root and flagged restricted/compressed. No separate OS cryptex mount is listed on this host.
- `/System/Library/dyld` and the standalone AppKit framework executable do not exist. The code is supplied by the cache.
- Installed `/usr/bin/update_dyld_shared_cache` is a no-op: arm64 `main` at 0x100000350 is `mov w0,#0; ret`. It cannot generate or activate this replacement.

## Installed dyld confirms private cache mechanism

File-only LLDB outputs are in installed-dyld-disassembly.txt and installed-dyld-policy.txt.

- CacheFinder at 0x373c0 reads `DYLD_SHARED_CACHE_DIR` at 0x37430, opens it, and prefers the supplied descriptor to ignition's cache descriptor.
- DyldCache constructor at 0x37a44 reads `DYLD_SHARED_REGION`, checks security permission and exact `private` bytes at 0x37b80–0x37bb4.
- loadDyldCache at 0x7435c branches to mapSplitCachePrivate (0x743f8) or reuses the existing system cache; a cache directory alone is insufficient to replace the already mapped global region.
- internalInstall at 0x2e8b0 directly calls `csr_check(0x10)`.
- The installed dyld(1) manual lines 191–200 documents private + alternate directory.

## Source-level explanation and scope

Apple's public source is dyld-1378, commit fd8d0c4d52320ebf64db34f3cb280310d905c5ae, not this host's dyld-27102. Use it to explain the matching verified paths; do not treat it as exact source for every current branch.

[DyldProcessConfig.cpp](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/dyld/DyldProcessConfig.cpp): 1161 cache-directory override; 1362 AMFI custom-cache permission; 1438–1510 macOS override/root policy; 886 boot dyld_flags applied only for internal installs. Thus SIP-disabled does not itself enable internal development-cache boot switches. On-disk AppKit replacement alone needs a proved root/override loader path.

[SharedCacheRuntime.cpp](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/dyld/SharedCacheRuntime.cpp): 295 signature registration, 640 private mapper, 1057 global mapper, 1258 mode selection. Private mode preflights all subcaches, detaches the caller's shared region, maps private segments, and performs fixups. Global mode uses a different kernel call and reuses the shared region on subsequent launches. Private success therefore does not test the global mapper or boot activation.

[XNU vm_unix.c](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/vm/vm_unix.c): global map setup 1340–1605 checks trusted cdhash or root ownership, SIP protection when unrestricted filesystem access is not allowed, optional directory enforcement, and signature coverage. In public macOS arm64 source, directory enforcement defaults off; current host also reports zero. This source supports a concrete root-owned cache deployment candidate, not a guarantee for an untested boot.

## Concrete global deployment boundary

The smallest candidate remains installing the verified modified `.01` into the OS cache set chosen by ignition, with the matching remaining subcaches, then creating a fresh system shared region at boot. Merely restarting OmniBlack does not change other apps' already mapped AppKit code. Killing WindowServer is not an adequate activation protocol. A full global activation must verify booted cache bytes and restart/reboot all consumers coherently.

There are separate checks to close before claiming an installation recipe is proven:

1. Establish the exact boot-selected Preboot cache set and whether macOS27 validates its cache-file contents against a Cryptex1 measurement or trusts only a registered CodeDirectory on this downgraded host. This cannot be inferred from writable Preboot or from a private-cache launch. Keep old cache files and boot recovery independently available before a global experiment.
2. Preserve root ownership/permissions and compatible subcache names, UUID relationships, signatures and matching OS build. Verify hashes after staging; never edit a live executable-mapped vnode in place.
3. Prove global mapper acceptance and then activation across a reboot. Existing shared-region reuse makes a same-session unmodified launch an invalid negative test for an otherwise correctly staged cache.

Apple's [LocalPolicy documentation](https://support.apple.com/en-ca/guide/security/secc745a0845/web) distinguishes `sip1` (SSV-root verification) from `spih` (Cryptex1 manifest, filesystem seals, associated trust cache). The installed cryptexctl-personalize(1) describes Apple service personalization; install(1) expects an Image4 manifest. Therefore disabling authenticated root is relevant if modifying `/usr/lib/dyld` or adding system-root frameworks/cache, but it is not established as necessary or sufficient for the Preboot-cache-only candidate. The current source's alternate system-cache boot switches also require the internal-policy condition absent here.

Stop boundary: private alternate-cache loading is now confirmed on this host; no claim that global deployment is impossible, already activated, or safe to install without the untested boot-layer checks. Native resize semantics remain parent's separate fixture tests.
