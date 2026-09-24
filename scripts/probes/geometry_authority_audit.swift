import Darwin
import Foundation
import MachO

struct ByteCheck: Encodable {
    let unslidAddress: String
    let expectedBytes: String
    let currentBytes: String?
    let matches: Bool
}

struct SiteReport: Encodable {
    let name: String
    let status: String
    let check: ByteCheck
    let replacementBytes: String
    let replacementStatus: String
    let context: [ByteCheck]
}

struct ImageReport: Encodable {
    let path: String
    let status: String
    let reason: String?
    let expectedUUID: String
    let imageUUID: String?
    let slide: String?
    let sites: [SiteReport]
}

struct AuditReport: Encodable {
    let schemaVersion = 1
    let status: String
    let mode = "read_only_own_process"
    let applied = false
    let nativeResizeVerified = false
    let limitation = "Opcode matches identify geometry authority barriers; replacement safety and transaction completion semantics remain unverified."
    let images: [ImageReport]
}

struct ExpectedBytes {
    let address: UInt64
    let bytes: [UInt8]
}

struct Site {
    let name: String
    let instruction: ExpectedBytes
    let replacement: [UInt8]
    let replacementStatus: String
    let context: [ExpectedBytes]
}

struct ImageSpec {
    let path: String
    let uuid: String
    let sites: [Site]
}

struct LoadedImage {
    let uuid: String
    let slide: Int
    let executableRanges: [Range<UInt64>]

    func bytes(at address: UInt64, count: Int) -> [UInt8]? {
        guard count > 0,
              let length = UInt64(exactly: count),
              !address.addingReportingOverflow(length).overflow,
              executableRanges.contains(where: { $0.lowerBound <= address && address + length <= $0.upperBound })
        else { return nil }
        let runtimeAddress: UInt64
        if slide >= 0 {
            let result = address.addingReportingOverflow(UInt64(slide))
            guard !result.overflow else { return nil }
            runtimeAddress = result.partialValue
        } else {
            let result = address.subtractingReportingOverflow(UInt64(slide.magnitude))
            guard !result.overflow else { return nil }
            runtimeAddress = result.partialValue
        }
        guard let pointerValue = UInt(exactly: runtimeAddress),
              let pointer = UnsafeRawPointer(bitPattern: pointerValue)
        else { return nil }
        return Array(UnsafeRawBufferPointer(start: pointer, count: count))
    }
}

func hex(_ value: UInt64) -> String { "0x" + String(value, radix: 16) }
func hexBytes(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined(separator: " ") }

func loadedImage(path: String) -> LoadedImage? {
    for index in 0 ..< _dyld_image_count() {
        guard let imageName = _dyld_get_image_name(index), String(cString: imageName) == path,
              let header = _dyld_get_image_header(index), header.pointee.magic == MH_MAGIC_64
        else { continue }
        let start = UnsafeRawPointer(header)
        let header64 = start.load(as: mach_header_64.self)
        let headerSize = MemoryLayout<mach_header_64>.size
        let commandBytes = Int(header64.sizeofcmds)
        guard commandBytes <= 262_144,
              Int(header64.ncmds) <= commandBytes / MemoryLayout<load_command>.size
        else { return nil }
        var offset = headerSize
        let end = headerSize + commandBytes
        var uuid: String?
        var ranges: [Range<UInt64>] = []
        for _ in 0 ..< header64.ncmds {
            guard offset <= end - MemoryLayout<load_command>.size else { return nil }
            let command = start.advanced(by: offset).loadUnaligned(as: load_command.self)
            let size = Int(command.cmdsize)
            guard size >= MemoryLayout<load_command>.size, size <= end - offset else { return nil }
            if command.cmd == LC_UUID {
                guard size >= MemoryLayout<uuid_command>.size else { return nil }
                let value = start.advanced(by: offset).loadUnaligned(as: uuid_command.self)
                uuid = UUID(uuid: value.uuid).uuidString
            } else if command.cmd == LC_SEGMENT_64 {
                guard size >= MemoryLayout<segment_command_64>.size else { return nil }
                let segment = start.advanced(by: offset).loadUnaligned(as: segment_command_64.self)
                let upper = segment.vmaddr.addingReportingOverflow(segment.vmsize)
                guard !upper.overflow else { return nil }
                if segment.initprot & (VM_PROT_READ | VM_PROT_EXECUTE) == (VM_PROT_READ | VM_PROT_EXECUTE) {
                    ranges.append(segment.vmaddr ..< upper.partialValue)
                }
            }
            offset += size
        }
        guard offset == end, let uuid else { return nil }
        return LoadedImage(uuid: uuid, slide: _dyld_get_image_vmaddr_slide(index), executableRanges: ranges)
    }
    return nil
}

func audit(_ spec: ImageSpec) -> ImageReport {
    let handle = dlopen(spec.path, RTLD_LAZY | RTLD_LOCAL)
    defer { if let handle { dlclose(handle) } }
    let image = handle == nil ? nil : loadedImage(path: spec.path)
    let supported = image?.uuid == spec.uuid
    func check(_ expected: ExpectedBytes) -> ByteCheck {
        let current = supported ? image?.bytes(at: expected.address, count: expected.bytes.count) : nil
        return ByteCheck(unslidAddress: hex(expected.address), expectedBytes: hexBytes(expected.bytes),
                         currentBytes: current.map(hexBytes), matches: current == expected.bytes)
    }
    let sites = spec.sites.map { site in
        let instruction = check(site.instruction)
        let context = site.context.map(check)
        return SiteReport(name: site.name,
                          status: instruction.matches && context.allSatisfy(\.matches) ? "matching" : "unsupported_build",
                          check: instruction, replacementBytes: hexBytes(site.replacement),
                          replacementStatus: site.replacementStatus, context: context)
    }
    let matching = supported && sites.allSatisfy { $0.status == "matching" }
    return ImageReport(path: spec.path, status: matching ? "matching" : "unsupported_build",
                       reason: matching ? nil : image == nil ? "image_unavailable_or_invalid" : supported ? "opcode_or_context_mismatch" : "image_uuid_mismatch",
                       expectedUUID: spec.uuid, imageUUID: image?.uuid,
                       slide: image.map { $0.slide < 0 ? "-" + hex(UInt64($0.slide.magnitude)) : hex(UInt64($0.slide)) }, sites: sites)
}

let specs = [
    ImageSpec(path: "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit",
              uuid: "96B08568-0412-377C-8DA9-42921276CC5D", sites: [
        Site(name: "NSCGSWindow_frame_settled_size_cache_override",
             instruction: ExpectedBytes(address: 0x1875354F8, bytes: [0x68, 0x00, 0x00, 0x36]),
             replacement: [0x03, 0x00, 0x00, 0x14], replacementStatus: "unvalidated_candidate_not_applied", context: [
                ExpectedBytes(address: 0x1875353F0, bytes: [0x88, 0x03, 0x00, 0x37]),
                ExpectedBytes(address: 0x1875354E8, bytes: [0x05, 0x00, 0x00, 0x14]),
                ExpectedBytes(address: 0x1875354F4, bytes: [0x68, 0xC2, 0x40, 0x39]),
                ExpectedBytes(address: 0x1875354FC, bytes: [0x60, 0x82, 0xC9, 0x3C, 0xE0, 0x0B, 0x80, 0x3D]),
             ]),
    ]),
    ImageSpec(path: "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight",
              uuid: "4960CB24-A64F-3724-93EA-7D4C340F305D", sites: [
        Site(name: "window_update_cached_relative_shape_owned_connection_skip",
             instruction: ExpectedBytes(address: 0x18299895C, bytes: [0x80, 0x01, 0x00, 0x37]),
             replacement: [0x1F, 0x20, 0x03, 0xD5], replacementStatus: "insufficient_pending_write_protection_not_applied", context: [
                ExpectedBytes(address: 0x182998954, bytes: [0x00, 0x24, 0x40, 0xB9, 0x38, 0xD3, 0x00, 0x94]),
                ExpectedBytes(address: 0x182998960, bytes: [0x68, 0x1A, 0x40, 0xF9, 0x68, 0x00, 0x00, 0xB4]),
             ]),
        Site(name: "window_invalidate_cache_unlocked_owned_connection_skip",
             instruction: ExpectedBytes(address: 0x18299979C, bytes: [0x20, 0x01, 0x00, 0x37]),
             replacement: [0x1F, 0x20, 0x03, 0xD5], replacementStatus: "insufficient_pending_write_protection_not_applied", context: [
                ExpectedBytes(address: 0x182999794, bytes: [0x00, 0x24, 0x40, 0xB9, 0xA8, 0xCF, 0x00, 0x94]),
                ExpectedBytes(address: 0x1829997A0, bytes: [0x60, 0x66, 0x40, 0xF9, 0x40, 0x00, 0x00, 0xB4]),
             ]),
    ]),
]

let reports = specs.map(audit)
let report = AuditReport(status: reports.allSatisfy { $0.status == "matching" } ? "matching" : "unsupported_build", images: reports)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let output = try encoder.encode(report)
FileHandle.standardOutput.write(output)
FileHandle.standardOutput.write(Data([0x0A]))
exit(report.status == "matching" ? 0 : 2)
