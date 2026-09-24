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
parser.add_argument("--suppress-layout-writeback", action="store_true")
args = parser.parse_args()
source = pathlib.Path("/System/Cryptexes/OS/System/Library/dyld")
name = "dyld_shared_cache_arm64e.01"
original = source / name
data = bytearray(original.read_bytes())
assert str(uuid.UUID(bytes=bytes(data[88:104]))) == "50adf859-893c-3873-8856-dcc96e771685"
mapping_offset, mapping_count = struct.unpack_from("<II", data, 16)
mapping = [struct.unpack_from("<QQQII", data, mapping_offset + i * 32) for i in range(mapping_count)]

def file_offset(address):
    matches = [offset + address - base for base, size, offset, _, _ in mapping if base <= address < base + size]
    assert len(matches) == 1
    return matches[0]

image_offset = file_offset(0x186914000)
magic, _, _, _, command_count, command_size = struct.unpack_from("<6I", data, image_offset)
assert magic == 0xfeedfacf
cursor = image_offset + 32
image_uuid = None
for _ in range(command_count):
    command, size = struct.unpack_from("<II", data, cursor)
    assert size >= 8 and cursor + size <= image_offset + 32 + command_size
    if command == 0x1b:
        image_uuid = str(uuid.UUID(bytes=bytes(data[cursor + 8:cursor + 24])))
    cursor += size
assert image_uuid == "96b08568-0412-377c-8da9-42921276cc5d"
sites = [(0x1872c56e8, bytes.fromhex("3efd3594")), (0x1872c57e0, bytes.fromhex("00fd3594"))]
if args.suppress_layout_writeback:
    sites.append((0x1875aa49c, bytes.fromhex("bd922a94")))
for address, expected in sites:
    offset = file_offset(address)
    assert data[offset:offset + 4] == expected
signature_offset, signature_size = struct.unpack_from("<QQ", data, 40)
magic, total_size, count = struct.unpack_from(">III", data, signature_offset)
assert magic == 0xfade0cc0 and total_size <= signature_size
directories = []
for index in range(count):
    slot, offset = struct.unpack_from(">II", data, signature_offset + 12 + index * 8)
    blob = signature_offset + offset
    magic, length = struct.unpack_from(">II", data, blob)
    if magic == 0xfade0c02:
        _, _, version, flags, hash_offset, _, special_count, code_count, code_limit = struct.unpack_from(">9I", data, blob)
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
            location = blob + hash_offset + page * 32
            assert data[location:location + 32] == digest, f"Invalid code page {page}"

verify_pages()
original_hash = hashlib.sha256(data).hexdigest()
modified_pages = set()
for address, expected in sites:
    offset = file_offset(address)
    data[offset:offset + 4] = bytes.fromhex("1f2003d5")
    for blob, hash_offset, _, _, page_shift in directories:
        page = offset >> page_shift
        modified_pages.add(page)
for blob, hash_offset, _, code_limit, page_shift in directories:
    for page in modified_pages:
        start = page << page_shift
        location = blob + hash_offset + page * 32
        data[location:location + 32] = hashlib.sha256(data[start:min(start + (1 << page_shift), code_limit)]).digest()
verify_pages()
args.destination.mkdir(parents=True, exist_ok=False)
for path in source.glob("dyld_shared_cache_arm64e*"):
    destination = args.destination / path.name
    if path.name == name:
        destination.write_bytes(data)
    else:
        destination.symlink_to(path)
manifest = {
    "purpose": "Offline OS receiver-policy experiment; not a system installation",
    "source": str(original),
    "destination": str(args.destination / name),
    "appkit_uuid": image_uuid,
    "source_sha256": original_hash,
    "modified_sha256": hashlib.sha256(data).hexdigest(),
    "sites": [{"address": hex(address), "file_offset": hex(file_offset(address)), "original": expected.hex(), "replacement": "1f2003d5"} for address, expected in sites],
    "rehashed_code_pages": sorted(modified_pages),
    "all_code_page_hashes_verified": True,
    "cache_uuids_retained_for_diagnostic_subcache_compatibility": True,
    "system_installed": False,
    "runtime_load_verified": False,
}
(args.destination.parent / (args.destination.name + "-manifest.json")).write_text(json.dumps(manifest, indent=2) + "\n")
print(json.dumps(manifest, indent=2))
