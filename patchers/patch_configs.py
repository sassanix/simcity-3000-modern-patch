#!/usr/bin/env python3
"""
SimCity 3000 Unlimited — Audio Config Patcher (AUDIO.INI & SEAPORT.FSC)

Patches the user's existing sound config files in-place (preserving .bak backups & CRLF):
  1. Apps/Res/Sound/AUDIO.INI:
     - Fixes 9 broken/typo SFX file paths (Zoom5Loop, Zoom3Loop, BuildingChurch,
       BuildingDefenseContractor, HumanResponseCheerB2, CityHall, Firedispatch,
       Policedispatch, Playground).
     - Restores Concrete Jungle (0x13, Music\\3kp5m.xa) with a unique non-colliding ID.
     - Enables SimCity 2000 Theme (0x0f, Music\\SC2KBug.xa) in the in-game music list.
     - Automatically enables SIM Broadway (0x14, Music\\3kg2.xa) ONLY if 3KG2.XA is
       present in Apps/Res/Sound/MUSIC/ on the user's disk.
  2. Apps/Res/Sound/Sfx/ZONES/SEAPORT/SEAPORT.FSC:
     - Fixes laploop.xa -> laploop.wav to match LAPLOOP.WAV on disk.
"""

import argparse
import hashlib
import shutil
import sys
from pathlib import Path

AUDIO_INI_SFX_AND_CORE_MUSIC: list[tuple[str, bytes, bytes]] = [
    (
        "HumanResponseCheerB2 (remove trailing tab)",
        b'160="HumanResponseCheerB2",32,1024,0,0,0,0,"Sfx\\Petitioners\\CheerB2.xa\t"',
        b'160="HumanResponseCheerB2",32,1024,0,0,0,0,"Sfx\\Petitioners\\CheerB2.xa"',
    ),
    (
        "Zoom5Loop (ambzoom5.WAV -> AMBLP5.WAV)",
        b'82="Zoom5Loop",32,1024,0,0,1,0,"","Sfx\\Zones\\ambzoom5.WAV"',
        b'82="Zoom5Loop",32,1024,0,0,1,0,"","Sfx\\Zones\\AMBLP5.WAV"',
    ),
    (
        "Zoom3Loop (ambzoom3.WAV -> Zoom3\\ZM3LOOP.WAV)",
        b'83="Zoom3Loop",32,1024,0,0,1,0,"","Sfx\\Zones\\ambzoom3.WAV"',
        b'83="Zoom3Loop",32,1024,0,0,1,0,"","Sfx\\Zones\\Zoom3\\ZM3LOOP.WAV"',
    ),
    (
        "BuildingChurch (Church.xa -> GChurch.xa)",
        b'0x108="BuildingChurch",32,1024,1,0,0,"Sfx\\Buildings\\Church.xa",100,600',
        b'0x108="BuildingChurch",32,1024,1,0,0,"Sfx\\Buildings\\GChurch.xa",100,600',
    ),
    (
        "BuildingDefenseContractor (remove stray tab)",
        b'0x10a="BuildingDefenseContractor",32,1024,1,0,0,"Sfx\\Buildings\t\\Defense.xa",100,600',
        b'0x10a="BuildingDefenseContractor",32,1024,1,0,0,"Sfx\\Buildings\\Defense.xa",100,600',
    ),
    (
        "CityHall (Cityhallg.xa -> cityhalg.xa)",
        b'0x185="CityHall",32,1024,1,0,0,"Sfx\\Buildings\\Cityhallg.xa",100,8000',
        b'0x185="CityHall",32,1024,1,0,0,"Sfx\\Buildings\\cityhalg.xa",100,8000',
    ),
    (
        "Firedispatch (Buildings -> Interface)",
        b'0x187="Firedispatch",32,1024,1,0,0,"Sfx\\Buildings\\Firedisg.xa",100,8000',
        b'0x187="Firedispatch",32,1024,1,0,0,"Sfx\\Interface\\Firedisg.xa",100,8000',
    ),
    (
        "Policedispatch (Buildings -> Interface)",
        b'0x188="Policedispatch",32,1024,1,0,0,"Sfx\\Buildings\\Poldisg.xa",100,8000',
        b'0x188="Policedispatch",32,1024,1,0,0,"Sfx\\Interface\\Poldisg.xa",100,8000',
    ),
    (
        "Playground (Playgrdg.xa -> play.xa)",
        b'0x18a="Playground",32,1024,1,0,0,"Sfx\\Buildings\\Playgrdg.xa",100,8000',
        b'0x18a="Playground",32,1024,1,0,0,"Sfx\\Buildings\\play.xa",100,8000',
    ),
    (
        "Music: Concrete Jungle (enable as unique ID 0x13)",
        b';0x0a="Concrete Jungle",0,"Music\\3kp5m.xa","",0,1,0,1',
        b'0x13="Concrete Jungle",0,"Music\\3kp5m.xa","",0,1,0,1',
    ),
    (
        "Music: SimCity 2000 Theme (show in song list)",
        b'0x0f="SimCity 2000 Theme",0,"Music\\SC2KBug.xa","",0,0,0,1',
        b'0x0f="SimCity 2000 Theme",0,"Music\\SC2KBug.xa","",0,1,0,1',
    ),
]

SIM_BROADWAY_RULE = (
    "Music: SIM Broadway (enable as unique ID 0x14)",
    b';0x01="SIM Broadway",0,"Music\\3kg2.xa","",0,1,0,1',
    b'0x14="SIM Broadway",0,"Music\\3kg2.xa","",0,1,0,1',
)

SEAPORT_RULE = (
    "Seaport lapping-water loop (laploop.xa -> laploop.wav)",
    b"\tlaploop.xa",
    b"\tlaploop.wav",
)


def find_ci_path(base: Path, *parts: str) -> Path | None:
    """Resolve a path case-insensitively under base (for Linux/Steam compatibility)."""
    cur = base
    for part in parts:
        direct = cur / part
        if direct.exists():
            cur = direct
            continue
        if not cur.is_dir():
            return None
        lower = part.lower()
        match = next((p for p in cur.iterdir() if p.name.lower() == lower), None)
        if match is None:
            return None
        cur = match
    return cur


def backup_once(path: Path) -> None:
    bak = path.with_suffix(path.suffix + ".bak")
    if not bak.exists():
        shutil.copy2(path, bak)
        print(f"Backed up {path} -> {bak}")


def revert_file(path: Path | None, label: str) -> None:
    if path is None:
        return
    bak = path.with_suffix(path.suffix + ".bak")
    if not bak.is_file():
        print(f"No backup found for {label} ({bak}); skipping.")
        return
    shutil.copy2(bak, path)
    print(f"Restored {path} from {bak}")


def patch_audio_ini(audio_ini: Path, has_3kg2: bool) -> None:
    raw = audio_ini.read_bytes()
    data = raw
    applied: list[str] = []
    already = 0

    rules = list(AUDIO_INI_SFX_AND_CORE_MUSIC)
    if has_3kg2:
        rules.append(SIM_BROADWAY_RULE)

    for label, old, new in rules:
        if old in data:
            data = data.replace(old, new, 1)
            applied.append(label)
        elif new in data:
            already += 1
        else:
            print(f"Warning: Pattern not found in {audio_ini.name}: {label}")

    if data == raw:
        print(f"{audio_ini} is already patched ({already}/{len(rules)} rules present).")
    else:
        backup_once(audio_ini)
        audio_ini.write_bytes(data)
        print(f"Patched {audio_ini} ({len(applied)} change(s) applied, {already} already present)")
        print(f"  SHA-256: {hashlib.sha256(data).hexdigest()}")

    if not has_3kg2:
        print(
            "Note: Optional track 'SIM Broadway' (Music/3KG2.XA) not found on disk — left disabled.\n"
            "      If you own 3KG2.XA from original SimCity 3000, drop it into Apps/Res/Sound/MUSIC/\n"
            "      and re-run this script to enable track 0x14 automatically."
        )


def patch_seaport_fsc(seaport_fsc: Path) -> None:
    raw = seaport_fsc.read_bytes()
    label, old, new = SEAPORT_RULE
    count = raw.count(old)
    if count > 0:
        data = raw.replace(old, new)
        backup_once(seaport_fsc)
        seaport_fsc.write_bytes(data)
        print(f"Patched {seaport_fsc} ({count} occurrence(s) of {label})")
        print(f"  SHA-256: {hashlib.sha256(data).hexdigest()}")
    elif new in raw:
        print(f"{seaport_fsc} is already patched.")
    else:
        print(f"Warning: Expected laploop reference not found in {seaport_fsc}.")


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Patch SimCity 3000 Unlimited AUDIO.INI and SEAPORT.FSC sound configs."
    )
    parser.add_argument(
        "game_dir",
        type=Path,
        help="Path to the SimCity 3000 Unlimited game directory.",
    )
    parser.add_argument(
        "--revert",
        action="store_true",
        help="Restore AUDIO.INI and SEAPORT.FSC from .bak backups.",
    )
    args = parser.parse_args()

    if not args.game_dir.is_dir():
        sys.exit(f"Error: Game directory not found: {args.game_dir}")

    audio_ini = find_ci_path(args.game_dir, "Apps", "Res", "Sound", "AUDIO.INI")
    seaport_fsc = find_ci_path(
        args.game_dir, "Apps", "Res", "Sound", "Sfx", "ZONES", "SEAPORT", "SEAPORT.FSC"
    )
    track_3kg2 = find_ci_path(args.game_dir, "Apps", "Res", "Sound", "MUSIC", "3KG2.XA")

    if args.revert:
        revert_file(audio_ini, "AUDIO.INI")
        revert_file(seaport_fsc, "SEAPORT.FSC")
        return

    if audio_ini is None:
        sys.exit(f"Error: Could not locate Apps/Res/Sound/AUDIO.INI under {args.game_dir}")

    patch_audio_ini(audio_ini, has_3kg2=track_3kg2 is not None and track_3kg2.is_file())

    if seaport_fsc is not None and seaport_fsc.is_file():
        patch_seaport_fsc(seaport_fsc)
    else:
        print("Warning: Apps/Res/Sound/Sfx/ZONES/SEAPORT/SEAPORT.FSC not found; skipping.")


if __name__ == "__main__":
    main()
