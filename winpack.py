"""SBDAT008 adapter adapted from TokioKaze's MIT Slotbound OddsMod. See PACKER-LICENSE.txt."""
import hashlib
import hmac
import os
import struct

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

MAGIC = b"SBDAT008"
IDX_MAGIC = b"SBIDX006"
KEY_RVAS = (0x22008, 0x22028, 0x22048)


def rva_to_off(exe, rva):
    pe = struct.unpack_from("<I", exe, 0x3C)[0]
    nsec = struct.unpack_from("<H", exe, pe + 6)[0]
    opt = struct.unpack_from("<H", exe, pe + 20)[0]
    sec = pe + 24 + opt
    for i in range(nsec):
        vsz, va, rawsz, raw = struct.unpack_from("<IIII", exe, sec + 40 * i + 8)
        if va <= rva < va + max(vsz, rawsz):
            return raw + (rva - va)
    raise ValueError("Incompatible Windows game package (check 15)")


def master_key(exe, dat):
    g = [exe[rva_to_off(exe, r):rva_to_off(exe, r) + 32] for r in KEY_RVAS]
    sec = bytes(a ^ b for a, b in zip(g[0], g[1]))
    return hashlib.sha256(sec + hashlib.sha256(exe).digest() + dat[0x18:0x38] + g[2]).digest()


def unpack(exe, dat):
    if dat[:8] != MAGIC or dat[-0x38:] != dat[:0x38]:
        raise ValueError("Incompatible Windows game package (check 26)")
    exe_size, payload = struct.unpack_from("<QQ", dat, 8)
    if exe_size != len(exe):
        raise ValueError("Incompatible Windows game package (check 28)")
    if payload + 0x8C != len(dat):
        raise ValueError("Incompatible Windows game package (check 32)")
    m = master_key(exe, dat)
    L = struct.unpack_from("<I", dat, 0x54)[0]
    aad = dat[:0x38] + dat[0x54:0x58]
    try:
        idx = AESGCM(hmac.new(m, b"slotbound:index:v6", hashlib.sha256).digest()).decrypt(
            dat[0x38:0x44], dat[0x58:0x58 + L] + dat[0x44:0x54], aad)
    except Exception:
        raise ValueError("Incompatible Windows game package (check 39)")
    if idx[:8] != IDX_MAGIC or struct.unpack_from("<I", idx, 12)[0] != 0:
        raise ValueError("Incompatible Windows game package (check 43)")
    n = struct.unpack_from("<I", idx, 8)[0]
    base = 0x58 + L
    data_region = dat[base:len(dat) - 0x38]
    if hashlib.sha256(data_region).digest() != idx[-32:]:
        raise ValueError("Incompatible Windows game package (check 47)")
    files, p, expect_off, prev = [], 16, 0, None
    for i in range(n):
        nl = struct.unpack_from("<H", idx, p)[0]
        rec = idx[p:p + nl + 0x3E]
        name = rec[2:2 + nl]
        off, sz = struct.unpack_from("<QQ", rec, 2 + nl)
        nonce, h = rec[nl + 0x12:nl + 0x1E], rec[nl + 0x1E:nl + 0x3E]
        if off != expect_off:
            raise ValueError("Incompatible Windows game package (check 55)")
        if i == 0 and name != b"@bootstrap":
            raise ValueError("Incompatible Windows game package (check 57)")
        if prev is not None and not prev < name:
            raise ValueError("Incompatible Windows game package (check 60)")
        blob = data_region[off:off + 16 + sz]
        k = hmac.new(m, b"slotbound:file:v6" + rec, hashlib.sha256).digest()
        pt = AESGCM(k).decrypt(nonce, blob[16:] + blob[:16], rec)
        if hashlib.sha256(pt).digest() != h:
            raise ValueError("Incompatible Windows game package (check 66)")
        files.append((name.decode(), pt))
        p += nl + 0x3E
        expect_off += 16 + sz
        prev = name
    if p != len(idx) - 32 or expect_off != len(data_region):
        raise ValueError("Incompatible Windows game package (check 69)")
    if not (6 <= len(files[0][1]) <= 0x100000):
        raise ValueError("Incompatible Windows game package (check 71)")
    return m, files


def repack(dat_template, m, files):
    hdr_salt = dat_template[0x18:0x38]
    exe_size = struct.unpack_from("<Q", dat_template, 8)[0]
    entries, blobs, off = [], [], 0
    for name, pt in files:
        nb = name.encode()
        nonce = os.urandom(12)
        rec = struct.pack("<H", len(nb)) + nb + struct.pack("<QQ", off, len(pt)) + nonce + hashlib.sha256(pt).digest()
        k = hmac.new(m, b"slotbound:file:v6" + rec, hashlib.sha256).digest()
        ct = AESGCM(k).encrypt(nonce, pt, rec)  # ct || tag
        blobs.append(ct[-16:] + ct[:-16])
        entries.append(rec)
        off += 16 + len(pt)
    data_region = b"".join(blobs)
    idx = IDX_MAGIC + struct.pack("<II", len(files), 0) + b"".join(entries) + hashlib.sha256(data_region).digest()
    L = len(idx)
    hdr = MAGIC + struct.pack("<QQ", exe_size, 4 + L + len(data_region)) + hdr_salt
    nonce = os.urandom(12)
    ik = hmac.new(m, b"slotbound:index:v6", hashlib.sha256).digest()
    ct = AESGCM(ik).encrypt(nonce, idx, hdr + struct.pack("<I", L))
    return b"".join([hdr, nonce, ct[-16:], struct.pack("<I", L), ct[:-16], data_region, hdr])
