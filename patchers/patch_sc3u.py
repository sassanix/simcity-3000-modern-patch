#!/usr/bin/env python3
"""
SimCity 3000 Unlimited — SC3U.exe Ultrawide & 4GB LAA Patcher

Patches Apps/SC3U.exe in-place (preserving a .bak backup) to:
  1. Bypass ClampOrSnapResolution so arbitrary widescreen/ultrawide resolutions are not snapped back.
  2. Replace IsResolutionSupported to allow any resolution >= 640x480 with width and height divisible by 8.
  3. Enable the PE IMAGE_FILE_LARGE_ADDRESS_AWARE (4GB) flag and recalculate the PE checksum.
"""

import argparse
import hashlib
import shutil
import struct
import sys
from pathlib import Path

SIG1 = bytes.fromhex("8b4c24048b44240853")        # ClampOrSnapResolution(*w, *h)
SIG2 = bytes.fromhex("8b4c24048b54240881f9")      # IsResolutionSupported(w, h)
PATCH1 = bytes.fromhex("c2080090")                # ret 8; nop

# Return 1 iff w >= 640 && h >= 480 && (w % 8 == 0) && (h % 8 == 0), else 0
PATCH2 = bytes.fromhex(
    "8b4c2404"       # mov ecx, [esp+4]   (width)
    "8b542408"       # mov edx, [esp+8]   (height)
    "81f980020000"   # cmp ecx, 640
    "7218"           # jb  fail
    "81fae0010000"   # cmp edx, 480
    "7210"           # jb  fail
    "f6c107"         # test cl, 7
    "750b"           # jne fail
    "f6c207"         # test dl, 7
    "7506"           # jne fail
    "6a01"           # push 1
    "58"             # pop eax
    "c20800"         # ret 8
    "33c0"           # xor eax, eax       (fail)
    "c20800"         # ret 8
)

LAA_FLAG = 0x0020  # IMAGE_FILE_LARGE_ADDRESS_AWARE


def calc_pe_checksum(buf: bytearray, csum_off: int) -> int:
    struct.pack_into("<I", buf, csum_off, 0)
    c = 0
    for i in range(0, len(buf), 2):
        w = buf[i] | ((buf[i + 1] << 8) if i + 1 < len(buf) else 0)
        c += w
        c = (c & 0xFFFF) + (c >> 16)
    c = (c & 0xFFFF) + (c >> 16)
    return c + len(buf)


def resolve_target(path: Path) -> Path:
    if path.is_dir():
        for rel in ("Apps/SC3U.exe", "SC3U.exe"):
            cand = path / rel
            if cand.is_file():
                return cand
    return path


def inspect_exe(buf: bytearray) -> tuple[bool, bool, int, int]:
    """Return (has_ultrawide_patch, has_laa, pe_off, chars)."""
    if len(buf) < 0x40 or buf[:2] != b"MZ":
        sys.exit("Error: Target is not a valid Windows PE executable.")
    pe_off = struct.unpack_from("<I", buf, 0x3C)[0]
    if pe_off + 24 + 68 > len(buf) or buf[pe_off : pe_off + 4] != b"PE\x00\x00":
        sys.exit("Error: Invalid PE signature in SC3U.exe.")
    chars = struct.unpack_from("<H", buf, pe_off + 22)[0]
    has_laa = bool(chars & LAA_FLAG)
    has_uw = buf.find(PATCH2) != -1
    return has_uw, has_laa, pe_off, chars


def revert_exe(target: Path) -> None:
    backup = target.with_suffix(target.suffix + ".bak")
    if not backup.is_file():
        print(f"No backup found at {backup}; nothing to revert.")
        return
    shutil.copy2(backup, target)
    print(f"Restored {target} from {backup}")


def patch_exe(target: Path, output: Path | None = None, check_only: bool = False) -> None:
    if not target.is_file():
        sys.exit(f"Error: {target} not found.")

    orig = target.read_bytes()
    buf = bytearray(orig)

    has_uw, has_laa, pe_off, chars = inspect_exe(buf)

    if check_only:
        print(f"File: {target}")
        print(f"  SHA-256:          {hashlib.sha256(orig).hexdigest()}")
        print(f"  Ultrawide patch:  {'YES' if has_uw else 'NO'}")
        print(f"  4GB LAA flag:     {'YES' if has_laa else 'NO'}")
        return

    if has_uw and has_laa:
        print(f"{target} is already patched (ultrawide + 4GB LAA).")
        if output is not None and output != target:
            output.write_bytes(buf)
        return

    off1 = buf.find(SIG1)
    off2 = buf.find(SIG2)

    if not has_uw:
        if off1 == -1 or off2 == -1:
            sys.exit(
                "Error: Expected resolution check signatures not found in SC3U.exe.\n"
                "Make sure you are patching an unmodified Steam/GOG/Retail SC3U.exe."
            )
        end2 = buf.find(bytes.fromhex("33c0c20800"), off2, off2 + 128)
        if end2 == -1:
            sys.exit("Error: Could not locate end of IsResolutionSupported function.")
        func2_end = end2 + 5

    dst = output if output is not None else target
    if dst == target:
        backup = target.with_suffix(target.suffix + ".bak")
        if not backup.exists():
            shutil.copy2(target, backup)
            print(f"Backed up original executable to {backup}")

    if not has_uw:
        buf[off1 : off1 + len(PATCH1)] = PATCH1
        buf[off2 : off2 + len(PATCH2)] = PATCH2
        buf[off2 + len(PATCH2) : func2_end] = b"\x90" * (func2_end - (off2 + len(PATCH2)))

    if not has_laa:
        struct.pack_into("<H", buf, pe_off + 22, chars | LAA_FLAG)

    csum_off = pe_off + 24 + 64
    new_csum = calc_pe_checksum(buf, csum_off)
    struct.pack_into("<I", buf, csum_off, new_csum)

    dst.write_bytes(buf)
    applied = []
    if not has_uw:
        applied.append("ultrawide resolutions")
    if not has_laa:
        applied.append("4GB LAA")
    print(f"Patched {dst} ({' + '.join(applied)})")
    print(f"  PE Checksum: 0x{new_csum:08x}")
    print(f"  SHA-256:     {hashlib.sha256(buf).hexdigest()}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Patch SimCity 3000 Unlimited (SC3U.exe) for ultrawide resolutions & 4GB LAA."
    )
    parser.add_argument(
        "target",
        type=Path,
        help="Path to Apps/SC3U.exe or the SimCity 3000 Unlimited game directory.",
    )
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=None,
        help="Write patched executable to a separate path instead of patching in-place.",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Inspect patch status without modifying the file.",
    )
    parser.add_argument(
        "--revert",
        action="store_true",
        help="Restore Apps/SC3U.exe from Apps/SC3U.exe.bak.",
    )
    args = parser.parse_args()

    target = resolve_target(args.target)
    if args.revert:
        revert_exe(target)
    else:
        patch_exe(target, output=args.output, check_only=args.check)


if __name__ == "__main__":
    main()
