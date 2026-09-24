import argparse
import hashlib
import json
import pathlib
import struct
import uuid

if not __debug__:
    raise SystemExit("Run without Python optimization; validation must remain enabled")

parser = argparse.ArgumentParser()
parser.add_argument("destination", type=pathlib.Path)
parser.add_argument("--sandbox-compatible", action="store_true")
args = parser.parse_args()
source = pathlib.Path("/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e.03")
target = args.destination / source.name
assert target.is_symlink() and target.resolve() == source.resolve()
data = bytearray(source.read_bytes())
assert str(uuid.UUID(bytes=bytes(data[88:104]))) == "604578de-96fc-3169-8bfe-dd6a07417549"
image = 0x6996000
magic, _, _, _, count, size = struct.unpack_from("<6I", data, image)
assert magic == 0xfeedfacf
cursor = image + 32
image_uuid = None
for _ in range(count):
    command, length = struct.unpack_from("<II", data, cursor)
    assert length >= 8 and cursor + length <= image + 32 + size
    if command == 0x1b:
        image_uuid = str(uuid.UUID(bytes=bytes(data[cursor + 8:cursor + 24])))
    cursor += length
assert image_uuid == "54fa4c44-30e9-3200-b870-5c7d2b75b167"
location = 0x69aea7d
original = b"com.apple.windowmanager.server\0"
replacement = b"org.omniblack.wmprobe_OpenStep\0" if args.sandbox_compatible else b"org.omniblack.wmprobe.serverxx\0"
assert len(original) == len(replacement)
assert data[location:location + len(original)] == original
signature_offset, signature_size = struct.unpack_from("<QQ", data, 40)
magic, total_size, count = struct.unpack_from(">III", data, signature_offset)
assert magic == 0xfade0cc0 and total_size <= signature_size
directories = []
for index in range(count):
    slot, offset = struct.unpack_from(">II", data, signature_offset + 12 + index * 8)
    blob = signature_offset + offset
    magic, length = struct.unpack_from(">II", data, blob)
    if magic == 0xfade0c02:
        _, _, _, flags, hash_offset, _, _, code_count, code_limit = struct.unpack_from(">9I", data, blob)
        hash_size, hash_type, _, page_shift = data[blob + 36:blob + 40]
        assert flags & 2 and hash_size == 32 and hash_type == 2 and page_shift == 14
        assert code_limit == signature_offset and code_count == (code_limit + (1 << page_shift) - 1) >> page_shift
        assert blob + hash_offset + code_count * hash_size <= blob + length
        directories.append((blob, hash_offset, code_count, code_limit, page_shift))
    elif slot == 65536:
        assert magic == 0xfade0b01 and length == 8
assert len(directories) == 1

def verify_pages():
    for blob, hash_offset, code_count, code_limit, page_shift in directories:
        for page in range(code_count):
            start = page << page_shift
            digest = hashlib.sha256(data[start:min(start + (1 << page_shift), code_limit)]).digest()
            slot = blob + hash_offset + page * 32
            assert data[slot:slot + 32] == digest, f"Invalid code page {page}"

verify_pages()
original_hash = hashlib.sha256(data).hexdigest()
data[location:location + len(original)] = replacement
for blob, hash_offset, _, code_limit, page_shift in directories:
    page = location >> page_shift
    assert (location + len(original) - 1) >> page_shift == page
    start = page << page_shift
    slot = blob + hash_offset + page * 32
    data[slot:slot + 32] = hashlib.sha256(data[start:min(start + (1 << page_shift), code_limit)]).digest()
verify_pages()
temporary = target.with_suffix(target.suffix + ".tmp")
with temporary.open("xb") as output:
    output.write(data)
temporary.replace(target)
manifest = {
    "purpose": "Offline WindowManagement endpoint replacement for isolated OS service experiment",
    "source": str(source), "destination": str(target), "windowmanagement_uuid": image_uuid,
    "file_offset": hex(location), "original_endpoint": original[:-1].decode(), "replacement_endpoint": replacement[:-1].decode(),
    "source_sha256": original_hash, "modified_sha256": hashlib.sha256(data).hexdigest(),
    "all_code_page_hashes_verified": True, "system_installed": False, "runtime_load_verified": False,
}
(args.destination.parent / (args.destination.name + "-endpoint-manifest.json")).write_text(json.dumps(manifest, indent=2) + "\n")
print(json.dumps(manifest, indent=2))
