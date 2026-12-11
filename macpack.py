"""Read and repack the supported locally owned Slotbound macOS package."""
from __future__ import annotations

import hashlib
import hmac
import os
import struct
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

MAGIC = b"SBMAC006"
INDEX_MAGIC = b"SBIDX006"


def architectures(exe: bytes):
    magic, count = struct.unpack_from(">II", exe)
    if magic != 0xCAFEBABE or count != 2:
        raise ValueError("Expected the supported universal macOS executable")
    result = []
    for i in range(count):
        cpu, subtype, off, size, align = struct.unpack_from(">IIIII", exe, 8 + 20 * i)
        data = exe[off:off + size]
        if len(data) != size or struct.unpack_from("<I", data)[0] != 0xFEEDFACF:
            raise ValueError("Invalid Mach-O architecture")
        result.append((cpu, subtype, data))
    return result


def load_commands(data: bytes):
    ncmds, size = struct.unpack_from("<II", data, 16)
    p = 32
    for _ in range(ncmds):
        cmd, length = struct.unpack_from("<II", data, p)
        if length < 8 or p + length > 32 + size:
            raise ValueError("Invalid Mach-O load command")
        yield cmd, p, length
        p += length
    if p != 32 + size:
        raise ValueError("Invalid Mach-O command sizes")


def image_digest(exe: bytes):
    archs = architectures(exe)
    digest = hashlib.sha256(b"SBMACHO1" + struct.pack("<I", len(archs)))
    for cpu, subtype, data in archs:
        end = 32 + struct.unpack_from("<I", data, 20)[0]
        header = bytearray(data[:end])
        signature = None
        linkedit = None
        for cmd, p, length in load_commands(data):
            if cmd == 0x1D:
                signature = struct.unpack_from("<I", data, p + 8)[0]
                header[p + 8:p + 16] = bytes(8)
            if cmd == 0x19 and data[p + 8:p + 24].rstrip(b"\0") == b"__LINKEDIT":
                linkedit = p
                header[p + 32:p + 40] = bytes(8)
                header[p + 48:p + 56] = bytes(8)
        if signature is None or linkedit is None or signature < end:
            raise ValueError("Missing expected Mach-O signature layout")
        part = hashlib.sha256(header + data[end:signature]).digest()
        digest.update(struct.pack("<II", cpu, subtype))
        digest.update(part)
    return digest.digest()


def master_key(exe: bytes):
    arm = next(data for cpu, _, data in architectures(exe) if cpu == 0x100000C)
    secret_va = 0x100010260
    for cmd, p, length in load_commands(arm):
        if cmd != 0x19:
            continue
        vm, vmsize, off, size = struct.unpack_from("<QQQQ", arm, p + 24)
        if vm <= secret_va and secret_va + 64 <= vm + size:
            start = off + secret_va - vm
            left, right = arm[start:start + 32], arm[start + 32:start + 64]
            secret = bytes(a ^ b for a, b in zip(left, right))
            return hashlib.sha256(secret + image_digest(exe)).digest()
    raise ValueError("Unsupported executable version")


def unpack(exe: bytes, package: bytes):
    if package[:8] != MAGIC or package[-24:] != package[:24]:
        raise ValueError("Unexpected package header/footer")
    payload, reserved = struct.unpack_from("<QQ", package, 8)
    if reserved or payload + 76 != len(package):
        raise ValueError("Invalid package length")
    key = master_key(exe)
    length = struct.unpack_from("<I", package, 52)[0]
    aad = package[:24] + package[52:56]
    index_key = hmac.new(key, b"slotbound:index:v6", hashlib.sha256).digest()
    index = AESGCM(index_key).decrypt(package[24:36], package[56:56 + length] + package[36:52], aad)
    if index[:8] != INDEX_MAGIC or struct.unpack_from("<I", index, 12)[0]:
        raise ValueError("Invalid package index")
    if exe.count(hashlib.sha256(index[:-32]).digest()) != 2:
        raise ValueError("Package index does not match the executable")
    region = package[56 + length:-24]
    if hashlib.sha256(region).digest() != index[-32:]:
        raise ValueError("Package data checksum mismatch")
    count = struct.unpack_from("<I", index, 8)[0]
    files = []
    p = 16
    expected_offset = 0
    for _ in range(count):
        nl = struct.unpack_from("<H", index, p)[0]
        record = index[p:p + nl + 62]
        name = record[2:2 + nl].decode("utf-8")
        if (files and files[-1][0] >= name) or (not files and name != "@bootstrap"):
            raise ValueError("Unexpected package entry order")
        off, size = struct.unpack_from("<QQ", record, nl + 2)
        nonce, checksum = record[nl + 18:nl + 30], record[nl + 30:nl + 62]
        if off != expected_offset:
            raise ValueError("Invalid entry offset")
        file_key = hmac.new(key, b"slotbound:file:v6" + record, hashlib.sha256).digest()
        blob = region[off:off + size + 16]
        plain = AESGCM(file_key).decrypt(nonce, blob[16:] + blob[:16], record)
        if hashlib.sha256(plain).digest() != checksum:
            raise ValueError("Entry checksum mismatch: " + name)
        files.append((name, plain))
        p += nl + 62
        expected_offset += size + 16
    if p != len(index) - 32 or expected_offset != len(region):
        raise ValueError("Invalid final package offsets")
    return key, files


def make_records(files):
    records = []
    off = 0
    for name, plain in files:
        nb = name.encode("utf-8")
        nonce = os.urandom(12)
        rec = struct.pack("<H", len(nb)) + nb + struct.pack("<QQ", off, len(plain)) + nonce + hashlib.sha256(plain).digest()
        records.append(rec)
        off += len(plain) + 16
    return records


def repack(key: bytes, files, records=None):
    records = make_records(files) if records is None else records
    blobs = []
    for (name, plain), rec in zip(files, records):
        nl = len(name.encode("utf-8"))
        nonce = rec[nl + 18:nl + 30]
        fk = hmac.new(key, b"slotbound:file:v6" + rec, hashlib.sha256).digest()
        ct = AESGCM(fk).encrypt(nonce, plain, rec)
        blobs.append(ct[-16:] + ct[:-16])
    region = b"".join(blobs)
    index = INDEX_MAGIC + struct.pack("<II", len(files), 0) + b"".join(records) + hashlib.sha256(region).digest()
    header = MAGIC + struct.pack("<QQ", 4 + len(index) + len(region), 0)
    nonce = os.urandom(12)
    length = struct.pack("<I", len(index))
    ik = hmac.new(key, b"slotbound:index:v6", hashlib.sha256).digest()
    ct = AESGCM(ik).encrypt(nonce, index, header + length)
    return header + nonce + ct[-16:] + length + ct[:-16] + region + header


def bind_package(exe: bytes, original_package: bytes, files):
    """Update both architecture copies of the package-index checksum."""
    old_key = master_key(exe)
    length = struct.unpack_from("<I", original_package, 52)[0]
    ik = hmac.new(old_key, b"slotbound:index:v6", hashlib.sha256).digest()
    old_index = AESGCM(ik).decrypt(original_package[24:36], original_package[56:56 + length] + original_package[36:52], original_package[:24] + original_package[52:56])
    old_hash = hashlib.sha256(old_index[:-32]).digest()
    records = make_records(files)
    index_prefix = INDEX_MAGIC + struct.pack("<II", len(files), 0) + b"".join(records)
    new_hash = hashlib.sha256(index_prefix).digest()
    if exe.count(old_hash) != 2:
        raise ValueError("Executable package-index references differ from supported build")
    revised_exe = exe.replace(old_hash, new_hash)
    return revised_exe, repack(master_key(revised_exe), files, records)


if __name__ == "__main__":
    app = Path.home() / "Library/Application Support/Steam/steamapps/common/Slotbound/Slotbound.app"
    key, files = unpack((app / "Contents/MacOS/Slotbound").read_bytes(), (app / "Contents/Resources/Slotbound.sbpak").read_bytes())
    print("Validated", len(files), "local package entries")
    for name, data in files:
        if any(t in name.lower() for t in ("luck", "integrity", "bootstrap", "constants", "version")) or name in ("main.lua", "conf.lua"):
            print(name, len(data), repr(data[:20]))
