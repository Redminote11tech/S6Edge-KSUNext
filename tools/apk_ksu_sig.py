#!/usr/bin/env python3
# Extract the (size, sha256) pair that KSU-Next's kernel/manager/apk_sign.c
# uses to identify the legit manager APK. Parses the APK v2 Signing Block the
# same way the kernel does: first signer -> signed_data -> first certificate.
import hashlib
import struct
import sys

APK_SIG_BLOCK_MAGIC = b"APK Sig Block 42"
V2_SIG_BLOCK_ID = 0x7109871A

def u32(buf, off): return struct.unpack_from("<I", buf, off)[0]
def u64(buf, off): return struct.unpack_from("<Q", buf, off)[0]

def find_eocd(data):
    # End-of-central-directory record is near the tail, variable due to comment
    max_comment = 0xFFFF
    search = min(len(data), max_comment + 22)
    tail = data[-search:]
    for i in range(len(tail) - 22, -1, -1):
        if tail[i:i+4] == b"PK\x05\x06":
            return len(data) - search + i
    raise SystemExit("no EOCD: not a valid zip")

def find_sig_block(data, eocd):
    cd_offset = u32(data, eocd + 16)
    if data[cd_offset - 16:cd_offset] != APK_SIG_BLOCK_MAGIC:
        raise SystemExit("no APK signing block magic — APK isn't v2/v3 signed")
    block_size = u64(data, cd_offset - 24)
    block_start = cd_offset - block_size - 8
    return block_start, cd_offset

def iter_pairs(data, start, cd_off):
    size = u64(data, start)
    end = start + 8 + size - 16  # stop before trailing size+magic
    off = start + 8
    while off < end:
        pair_len = u64(data, off)
        pair_id = u32(data, off + 8)
        yield pair_id, off + 12, pair_len - 4
        off += 8 + pair_len

def extract_first_cert(v2_value_off, data):
    # v2 block value: length-prefixed sequence-of-signers
    off = v2_value_off
    _signers_seq_len = u32(data, off); off += 4
    _signer_len = u32(data, off); off += 4
    _signed_data_len = u32(data, off); off += 4
    digests_len = u32(data, off); off += 4
    off += digests_len                            # skip digests
    _certs_seq_len = u32(data, off); off += 4
    cert_len = u32(data, off); off += 4
    cert = data[off:off + cert_len]
    return cert_len, cert

def main(path):
    with open(path, "rb") as f:
        data = f.read()
    eocd = find_eocd(data)
    block_start, cd_off = find_sig_block(data, eocd)
    for pid, voff, vlen in iter_pairs(data, block_start, cd_off):
        if pid == V2_SIG_BLOCK_ID:
            size, cert = extract_first_cert(voff, data)
            h = hashlib.sha256(cert).hexdigest()
            print(f"file:   {path}")
            print(f"size:   0x{size:x}  ({size} bytes)")
            print(f"sha256: {h}")
            return
    raise SystemExit("no v2 signer block found")

if __name__ == "__main__":
    for p in sys.argv[1:]:
        main(p)
        print()
