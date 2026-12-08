import Foundation
import Darwin

let testTargets = [
    "/Users/barut/OmniBlack/Package.swift",
    "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Info.plist",
    "/bin/cat"
]

print("=== Probing candidate volumes ===")
let probePaths = Set(["/Users/barut", "/", "/System/Volumes/Data", "/System/Volumes/Preboot"])
var candidateFsids: [(path: String, fsid: fsid_t)] = []

for probePath in probePaths {
    var sfs = statfs()
    if statfs(probePath, &sfs) == 0 {
        candidateFsids.append((probePath, sfs.f_fsid))
        print("Probe path '\(probePath)': fsid = (\(sfs.f_fsid.val.0), \(sfs.f_fsid.val.1))")
    }
}

print("\n=== Testing OID resolution via fsgetpath ===")
for target in testTargets {
    var st = stat()
    guard stat(target, &st) == 0 else {
        print("ERROR: Could not stat \(target)")
        continue
    }
    let oid = UInt64(st.st_ino)
    print("\nTarget: \(target)")
    print("  st_ino (OID): \(oid)")
    print("  st_dev: \(st.st_dev)")

    var resolvedPath: String? = nil
    var resolvingFsidPath: String? = nil

    var pathBuffer = [CChar](repeating: 0, count: 1024)

    for (probePath, var fsid) in candidateFsids {
        let ret = fsgetpath(&pathBuffer, pathBuffer.count, &fsid, oid)
        if ret > 0 {
            pathBuffer.withUnsafeBufferPointer { ptr in
                if let base = ptr.baseAddress {
                    resolvedPath = String(cString: base)
                    resolvingFsidPath = probePath
                }
            }
            break
        }
    }

    if let resolved = resolvedPath, let matchedProbe = resolvingFsidPath {
        print("  SUCCESS: Resolved via fsid of '\(matchedProbe)'")
        print("  Resolved path: \(resolved)")
        // Check if file exists at resolved path
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: resolved)
        print("  File exists at resolved path? \(exists)")
    } else {
        print("  FAILURE: Could not resolve OID \(oid) via any candidate fsid!")
    }
}
