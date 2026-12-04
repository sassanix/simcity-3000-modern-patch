#!/usr/bin/env python3
"""
SimCity 3000 Unlimited — AUDIO.DLL Ambient Sound Engine Patcher

Fixes 5 verified engine bugs in Apps/AUDIO.DLL (Steam / GOG / Retail 184,320-byte DLL):
  1. Uninitialized stack byte at 0x1000fa04 destroying ambient sound clips immediately on creation.
  2. Startup race condition (0x0413/0x0420 arriving before 0x040e city pointer) causing silent ambience.
  3. Landfill (Garbage.fsc, slot 14) disabled in zone normalization (0x10008549) & early exit on normTotal==0 (0x1000ac2c).
  4. Ambient voice count truncation in GetMinVoices (0x1000e5f5) & GetMaxVoices (0x1000e64c) rounding down to 0 voices.
  5. Missing NULL guards before dereferencing UndergroundLoop (0x10009cc5) & Zoom4Loop (0x10009f2c).
"""

import argparse
import hashlib
import shutil
import struct
import sys
from pathlib import Path

IMG_BASE = 0x10000000
EXPECTED_ORIG_VSZ = 0x1EC2E
EXPECTED_PATCHED_VSZ = 0x1ECD7
CAVE_VA = 0x1001FC30


def rel32(src_next_va: int, dst_va: int) -> bytes:
    return struct.pack("<i", dst_va - src_next_va)


def va_to_off(va: int) -> int:
    # .text has VirtualAddress = 0x1000, PointerToRawData = 0x1000
    assert 0x10001000 <= va < 0x10020000, f"VA out of .text: 0x{va:08x}"
    return va - IMG_BASE


def patch_bytes(buf: bytearray, va: int, expected: bytes, replacement: bytes, label: str) -> None:
    off = va_to_off(va)
    actual = bytes(buf[off : off + len(expected)])
    if actual != expected:
        raise RuntimeError(
            f"[{label}] Byte mismatch at VA 0x{va:08x} (off 0x{off:x}):\n"
            f"  expected: {expected.hex(' ')}\n"
            f"  actual:   {actual.hex(' ')}"
        )
    assert len(replacement) == len(expected), f"[{label}] Length mismatch"
    buf[off : off + len(replacement)] = replacement


def calc_pe_checksum(data: bytes, cs_off: int) -> int:
    s = 0
    for i in range(0, len(data), 2):
        if i == cs_off or i == cs_off + 2:
            continue
        w = struct.unpack_from("<H", data, i)[0]
        s += w
        s = (s & 0xFFFF) + (s >> 16)
    s = (s & 0xFFFF) + (s >> 16)
    return s + len(data)


def resolve_target(path: Path) -> Path:
    if path.is_dir():
        for rel in ("Apps/AUDIO.DLL", "Apps/audio.dll", "AUDIO.DLL", "audio.dll"):
            cand = path / rel
            if cand.is_file():
                return cand
    return path


def parse_pe_layout(buf: bytearray) -> tuple[int, int, int]:
    """Validate PE header and .text section; return (pe_off, sec0_off, text_vsz)."""
    if len(buf) < 0x20000 or buf[:2] != b"MZ":
        sys.exit("Error: Target is not a valid AUDIO.DLL PE binary.")
    pe = struct.unpack_from("<I", buf, 0x3C)[0]
    if pe + 24 + 68 > len(buf) or buf[pe : pe + 4] != b"PE\x00\x00":
        sys.exit("Error: Invalid PE header in AUDIO.DLL.")
    opt_sz = struct.unpack_from("<H", buf, pe + 20)[0]
    img_base = struct.unpack_from("<I", buf, pe + 24 + 28)[0]
    if img_base != IMG_BASE:
        sys.exit(f"Error: Unexpected ImageBase 0x{img_base:08x} (expected 0x{IMG_BASE:08x}).")
    sec0 = pe + 24 + opt_sz
    name, vsz, vrva, rsz, rptr = struct.unpack_from("<8sIIII", buf, sec0)
    if not (name.startswith(b".text") and vrva == 0x1000 and rptr == 0x1000 and rsz == 0x1F000):
        sys.exit("Error: Unexpected .text section layout in AUDIO.DLL.")
    return pe, sec0, vsz


def is_already_patched(buf: bytearray, vsz: int) -> bool:
    if vsz != EXPECTED_PATCHED_VSZ:
        return False
    # Check Bug 1 & Bug 3a patched sites as fast signature verification
    bug1 = bytes(buf[va_to_off(0x1000FA04) : va_to_off(0x1000FA04) + 4])
    bug3a = bytes(buf[va_to_off(0x10008549) : va_to_off(0x10008549) + 1])
    return bug1 == bytes.fromhex("85 c0 90 90") and bug3a == bytes.fromhex("56")


def revert_audio_dll(target: Path) -> None:
    backup = target.with_suffix(target.suffix + ".bak")
    if not backup.is_file():
        print(f"No backup found at {backup}; nothing to revert.")
        return
    shutil.copy2(backup, target)
    print(f"Restored {target} from {backup}")


def patch_audio_dll(src_path: Path, dst_path: Path | None = None, check_only: bool = False) -> None:
    if not src_path.is_file():
        sys.exit(f"Error: {src_path} not found.")

    raw = src_path.read_bytes()
    buf = bytearray(raw)
    pe, sec0, vsz = parse_pe_layout(buf)
    patched = is_already_patched(buf, vsz)

    if check_only:
        print(f"File: {src_path}")
        print(f"  SHA-256:       {hashlib.sha256(raw).hexdigest()}")
        print(f"  .text VSize:   0x{vsz:05x}")
        print(f"  Audio patch:   {'YES' if patched else 'NO'}")
        return

    if patched:
        print(f"{src_path} is already patched (5 ambient sound engine fixes).")
        if dst_path is not None and dst_path != src_path:
            dst_path.write_bytes(buf)
        return

    if vsz != EXPECTED_ORIG_VSZ:
        sys.exit(
            f"Error: Unexpected .text VirtualSize 0x{vsz:x} (expected 0x{EXPECTED_ORIG_VSZ:x}).\n"
            "Make sure you are patching an unmodified Steam/GOG/Retail AUDIO.DLL."
        )

    # Verify code cave at 0x1001fc30..0x1001fd30 is all zero
    cave_off = va_to_off(CAVE_VA)
    if not all(b == 0 for b in buf[cave_off : cave_off + 0x100]):
        sys.exit("Error: Code cave at 0x1001fc30 is not empty; refusing to overwrite.")

    # Build code cave stubs sequentially
    cursor = CAVE_VA
    cave = bytearray()

    def emit(b: bytes) -> int:
        nonlocal cursor
        start = cursor
        cave.extend(b)
        cursor += len(b)
        return start

    # --- Stub 2a: PendingCityRun (called via je from 0x100093de when [esi+0x18c]==0) ---
    stub_pending_city = cursor
    emit(b"\xc6\x46\x7f\x01")                       # mov BYTE PTR [esi+0x7f], 1
    emit(b"\xe9" + rel32(cursor + 5, 0x100095C1))   # jmp 0x100095c1

    # --- Stub 2b: CheckPendingCityRun (called via jmp from 0x10009448 after [esi+0x18c] set) ---
    stub_check_pending = cursor
    emit(b"\x80\x7e\x7f\x00")                       # cmp BYTE PTR [esi+0x7f], 0
    emit(b"\x0f\x84" + rel32(cursor + 6, 0x100095C1))  # je 0x100095c1
    emit(b"\xc6\x46\x7f\x00")                       # mov BYTE PTR [esi+0x7f], 0
    emit(b"\x83\xbe\x8c\x01\x00\x00\x00")           # cmp DWORD PTR [esi+0x18c], 0
    emit(b"\x0f\x84" + rel32(cursor + 6, 0x100095C1))  # je 0x100095c1
    emit(b"\xe9" + rel32(cursor + 5, 0x100093E4))   # jmp 0x100093e4

    # --- Stub 4a: GetMinVoices ceil rounding (from 0x1000e601, returns to 0x1000e60b) ---
    # Entry: eax = density_pct, esi = fsc, ecx = this (must preserve ecx, esi)
    stub_min_voices = cursor
    emit(b"\x0f\xaf\x46\x0c")                       # imul eax, DWORD PTR [esi+0xc]
    emit(b"\x85\xc0")                               # test eax, eax
    jle_zero_min_pos = len(cave)
    emit(b"\x7e\x00")                               # jle .zero_min (patch rel8)
    emit(b"\x83\xc0\x63")                           # add eax, 0x63 (+99)
    emit(b"\x99")                                   # cdq
    emit(b"\x6a\x64\x5f")                           # push 0x64; pop edi
    emit(b"\xf7\xff")                               # idiv edi
    emit(b"\x3b\x46\x0c")                           # cmp eax, DWORD PTR [esi+0xc]
    emit(b"\x7e\x03")                               # jle +3 (skip mov)
    emit(b"\x8b\x46\x0c")                           # mov eax, DWORD PTR [esi+0xc]
    emit(b"\xe9" + rel32(cursor + 5, 0x1000E60B))   # jmp 0x1000e60b
    zero_min_off = len(cave)
    cave[jle_zero_min_pos + 1] = zero_min_off - (jle_zero_min_pos + 2)
    emit(b"\x33\xc0")                               # xor eax, eax
    emit(b"\xe9" + rel32(cursor + 5, 0x1000E60B))   # jmp 0x1000e60b

    # --- Stub 4b: GetMaxVoices ceil rounding (from 0x1000e64c, returns via ret) ---
    # Entry: ecx = this (clobbers only eax, ecx, edx)
    stub_max_voices = cursor
    emit(b"\x8b\x51\x30")                           # mov edx, DWORD PTR [ecx+0x30]
    emit(b"\x8b\x52\x10")                           # mov edx, DWORD PTR [edx+0x10] (fsc->max)
    emit(b"\x8b\x81\xa4\x40\x00\x00")               # mov eax, DWORD PTR [ecx+0x40a4] (density)
    emit(b"\x85\xc0")                               # test eax, eax
    jle_zero_max_pos = len(cave)
    emit(b"\x7e\x00")                               # jle .zero_max (patch rel8)
    emit(b"\x0f\xaf\xc2")                           # imul eax, edx
    emit(b"\x83\xc0\x63")                           # add eax, 0x63 (+99)
    emit(b"\x52")                                   # push edx
    emit(b"\x99")                                   # cdq
    emit(b"\xb9\x64\x00\x00\x00")                   # mov ecx, 0x64
    emit(b"\xf7\xf9")                               # idiv ecx
    emit(b"\x5a")                                   # pop edx
    emit(b"\x3b\xc2")                               # cmp eax, edx
    emit(b"\x7e\x02")                               # jle +2
    emit(b"\x8b\xc2")                               # mov eax, edx
    emit(b"\xc3")                                   # ret
    zero_max_off = len(cave)
    cave[jle_zero_max_pos + 1] = zero_max_off - (jle_zero_max_pos + 2)
    emit(b"\x33\xc0")                               # xor eax, eax
    emit(b"\xc3")                                   # ret

    # --- Stub 5a: UndergroundLoop NULL guard (from 0x10009cc5) ---
    stub_subloop_null = cursor
    emit(b"\x8b\x8e\x08\x03\x00\x00")               # mov ecx, DWORD PTR [esi+0x308]
    emit(b"\x33\xdb")                               # xor ebx, ebx
    emit(b"\x85\xc9")                               # test ecx, ecx
    emit(b"\x0f\x84" + rel32(cursor + 6, 0x10009CF3))  # je 0x10009cf3
    emit(b"\xe9" + rel32(cursor + 5, 0x10009CCD))   # jmp 0x10009ccd

    # --- Stub 5b: Zoom4Loop NULL guard (from 0x10009f2c) ---
    stub_zm4loop_null = cursor
    emit(b"\x8b\x8e\xd4\x02\x00\x00")               # mov ecx, DWORD PTR [esi+0x2d4]
    emit(b"\x85\xc9")                               # test ecx, ecx
    emit(b"\x0f\x84" + rel32(cursor + 6, 0x10009F5C))  # je 0x10009f5c
    emit(b"\x83\xbe\xbc\x09\x00\x00\x04")           # cmp DWORD PTR [esi+0x9bc], 4
    emit(b"\xe9" + rel32(cursor + 5, 0x10009F39))   # jmp 0x10009f39

    # Write code cave into .text padding and bump .text VirtualSize
    assert len(cave) < 0x100, f"Code cave unexpectedly large: {len(cave)}"
    buf[cave_off : cave_off + len(cave)] = cave
    new_vsz = (CAVE_VA - 0x10001000) + len(cave)
    struct.pack_into("<I", buf, sec0 + 8, new_vsz)

    # Apply inline patches
    # Bug 1: Uninitialized stack byte at 0x1000fa04 -> test eax, eax; nop; nop
    patch_bytes(
        buf,
        0x1000FA04,
        bytes.fromhex("80 7d 0b 00"),
        bytes.fromhex("85 c0 90 90"),
        "Bug1_uninit_stack",
    )

    # Bug 2a: Constructor init [esi+0x7c..0x7f] = {0, 1, 0, 0}
    patch_bytes(
        buf,
        0x10004FC3,
        bytes.fromhex("88 5e 7c c6 46 7d 01 88 5e 7e"),
        bytes.fromhex("c7 46 7c 00 01 00 00 90 90 90"),
        "Bug2a_ctor_init7f",
    )

    # Bug 2b: City unload clear BOTH [esi+0x7e] and [esi+0x7f] (ebx == 0 here)
    patch_bytes(
        buf,
        0x10009573,
        bytes.fromhex("80 66 7e 00"),
        bytes.fromhex("66 89 5e 7e"),
        "Bug2b_unload_clr7f",
    )

    # Bug 2c: City Running NULL-city branch -> je stub_pending_city
    patch_bytes(
        buf,
        0x100093DE,
        bytes.fromhex("0f 84 dd 01 00 00"),
        b"\x0f\x84" + rel32(0x100093DE + 6, stub_pending_city),
        "Bug2c_city_run_je",
    )

    # Bug 2d: Set City Pointer exit -> jmp stub_check_pending
    patch_bytes(
        buf,
        0x10009448,
        bytes.fromhex("e9 74 01 00 00"),
        b"\xe9" + rel32(0x10009448 + 5, stub_check_pending),
        "Bug2d_set_city_jmp",
    )

    # Bug 3a: Enable Landfill (Garbage.fsc, slot 14) in zone normalization (push ebx -> push esi)
    patch_bytes(
        buf,
        0x10008549,
        bytes.fromhex("53"),
        bytes.fromhex("56"),
        "Bug3a_landfill_enable",
    )

    # Bug 3b: On normTotal == 0, jump to 0x1000ac98 (fade out 0-zones & still play Construction)
    patch_bytes(
        buf,
        0x1000AC2C,
        bytes.fromhex("0f 84 cf 01 00 00"),
        b"\x0f\x84" + rel32(0x1000AC2C + 6, 0x1000AC98),
        "Bug3b_norm0_fadeout",
    )

    # Bug 4a: GetMinVoices ceil rounding
    patch_bytes(
        buf,
        0x1000E601,
        bytes.fromhex("6a 64 0f af 46 0c 99 5f f7 ff"),
        b"\xe9" + rel32(0x1000E601 + 5, stub_min_voices) + b"\x90" * 5,
        "Bug4a_min_voices",
    )

    # Bug 4b: GetMaxVoices ceil rounding
    patch_bytes(
        buf,
        0x1000E64C,
        bytes.fromhex("8b 41 30 6a 64 8b 40 10 0f af 81 a4 40 00 00 99 59 f7 f9 c3"),
        b"\xe9" + rel32(0x1000E64C + 5, stub_max_voices) + b"\x90" * 15,
        "Bug4b_max_voices",
    )

    # Bug 5a: UndergroundLoop NULL guard
    patch_bytes(
        buf,
        0x10009CC5,
        bytes.fromhex("8b 8e 08 03 00 00 33 db"),
        b"\xe9" + rel32(0x10009CC5 + 5, stub_subloop_null) + b"\x90" * 3,
        "Bug5a_subloop_null",
    )

    # Bug 5b: Zoom4Loop NULL guard
    patch_bytes(
        buf,
        0x10009F2C,
        bytes.fromhex("83 be bc 09 00 00 04 8b 8e d4 02 00 00"),
        b"\xe9" + rel32(0x10009F2C + 5, stub_zm4loop_null) + b"\x90" * 8,
        "Bug5b_zm4loop_null",
    )

    # Recalculate PE checksum
    cs_off = pe + 24 + 64
    new_cs = calc_pe_checksum(bytes(buf), cs_off)
    struct.pack_into("<I", buf, cs_off, new_cs)

    target_out = dst_path if dst_path is not None else src_path
    if target_out == src_path:
        backup = src_path.with_suffix(src_path.suffix + ".bak")
        if not backup.exists():
            shutil.copy2(src_path, backup)
            print(f"Backed up original AUDIO.DLL to {backup}")

    target_out.write_bytes(buf)

    print(f"Patched AUDIO.DLL written to: {target_out}")
    print(f"  Code cave:         0x{CAVE_VA:08x}..0x{cursor:08x} ({len(cave)} bytes)")
    print(f"  .text VirtualSize: 0x{vsz:05x} -> 0x{new_vsz:05x}")
    print(f"  PE Checksum:       0x{new_cs:08x}")
    print(f"  Original SHA-256:  {hashlib.sha256(raw).hexdigest()}")
    print(f"  Patched  SHA-256:  {hashlib.sha256(buf).hexdigest()}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Patch SimCity 3000 Unlimited (AUDIO.DLL) to fix 5 ambient sound engine bugs."
    )
    parser.add_argument(
        "target",
        type=Path,
        help="Path to Apps/AUDIO.DLL or the SimCity 3000 Unlimited game directory.",
    )
    parser.add_argument(
        "legacy_output",
        type=Path,
        nargs="?",
        default=None,
        help="Optional output path (for backwards compatibility with two-argument usage).",
    )
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=None,
        help="Write patched DLL to a separate path instead of patching in-place.",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Inspect patch status without modifying the file.",
    )
    parser.add_argument(
        "--revert",
        action="store_true",
        help="Restore Apps/AUDIO.DLL from Apps/AUDIO.DLL.bak.",
    )
    args = parser.parse_args()

    target = resolve_target(args.target)
    output = args.output or args.legacy_output

    if args.revert:
        revert_audio_dll(target)
    else:
        patch_audio_dll(target, dst_path=output, check_only=args.check)


if __name__ == "__main__":
    main()
