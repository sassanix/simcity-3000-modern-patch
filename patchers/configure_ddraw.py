#!/usr/bin/env python3
"""
SimCity 3000 Unlimited — cnc-ddraw Configuration Utility

Configures Apps/ddraw.ini (from official cnc-ddraw v7.1.0.0+) for SimCity 3000 Unlimited:
  - Routes DirectDraw through Direct3D 9 (DXVK/Vulkan on Linux Proton; native D3D9 on Windows)
    so Steam Overlay (F12 screenshots), Alt+Tab, and ultrawide resolutions work cleanly.
  - Adds an explicit [SC3U] game preset (stock cnc-ddraw only ships [SC3] for vanilla SC3000).
  - Keeps maxgameticks=60 so map scrolling & animations run at intended speed, while setting
    maxfps (default -1 = screen refresh rate, or custom e.g. 144) and vsync=false.
"""

import argparse
import re
import sys
from pathlib import Path

SECTION_RE = re.compile(r"^\[([^\]]+)\]\s*$")
KV_RE = re.compile(r"^([A-Za-z0-9_]+)\s*=")


def build_global_overrides(fps: int) -> dict[str, str]:
    return {
        "maxfps": str(fps),
        "vsync": "false",
        "renderer": "direct3d9",
        "savesettings": "0",
        "d3d9_filter": "1",
        "noactivateapp": "true",
        "singlecpu": "false",
        "resolutions": "2",
    }


def build_sc3u_block(fps: int, eol: str) -> list[str]:
    return [
        f"; SimCity 3000 Unlimited (Direct3D 9 / DXVK + Ultrawide + High Refresh){eol}",
        f"[SC3U]{eol}",
        f"renderer=direct3d9{eol}",
        f"resolutions=2{eol}",
        f"maxfps={fps}{eol}",
        f"vsync=false{eol}",
        f"minfps=-1{eol}",
        f"maxgameticks=60{eol}",
        f"nonexclusive=true{eol}",
        f"noactivateapp=true{eol}",
        f"singlecpu=false{eol}",
    ]


def configure_ini_text(text: str, fps: int) -> str:
    eol = "\r\n" if "\r\n" in text else "\n"
    lines = text.splitlines(keepends=True)
    if lines and not lines[-1].endswith(("\r\n", "\n")):
        lines[-1] += eol

    global_overrides = build_global_overrides(fps)
    sc3u_block = build_sc3u_block(fps, eol)

    # Pass 1: Update keys inside [ddraw], and track which keys were updated
    updated_global: set[str] = set()
    section: str | None = None
    out: list[str] = []

    i = 0
    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        m_sec = SECTION_RE.match(stripped)
        if m_sec:
            # Before leaving [ddraw], insert any missing global override keys
            if section == "ddraw":
                for k, v in global_overrides.items():
                    if k not in updated_global:
                        out.append(f"{k}={v}{eol}")
                        updated_global.add(k)
            section = m_sec.group(1)

            # Skip any existing [SC3U] section (we will re-insert cleanly)
            if section.lower() == "sc3u":
                # Also remove our immediately preceding comment line if present
                if out and out[-1].lstrip().startswith("; SimCity 3000 Unlimited"):
                    out.pop()
                if out and out[-1].strip() == "":
                    out.pop()
                i += 1
                while i < len(lines) and not SECTION_RE.match(lines[i].strip()):
                    i += 1
                section = None
                continue

            out.append(line)
            i += 1
            continue

        if section == "ddraw":
            m_kv = KV_RE.match(stripped)
            if m_kv:
                key = m_kv.group(1).lower()
                if key in global_overrides:
                    out.append(f"{m_kv.group(1)}={global_overrides[key]}{eol}")
                    updated_global.add(key)
                    i += 1
                    continue

        out.append(line)
        i += 1

    # Handle case where [ddraw] was the only section or absent
    if section == "ddraw":
        for k, v in global_overrides.items():
            if k not in updated_global:
                out.append(f"{k}={v}{eol}")
                updated_global.add(k)
    elif not updated_global:
        # File had no [ddraw] section at all: prepend one
        header = [f"[ddraw]{eol}"] + [f"{k}={v}{eol}" for k, v in global_overrides.items()] + [eol]
        out = header + out

    # Pass 2: Insert [SC3U] right after [SC3] if present, otherwise append to EOF
    inserted = False
    final_lines: list[str] = []
    idx = 0
    while idx < len(out):
        line = out[idx]
        final_lines.append(line)
        m_sec = SECTION_RE.match(line.strip())
        if not inserted and m_sec and m_sec.group(1).lower() == "sc3":
            idx += 1
            while idx < len(out) and not SECTION_RE.match(out[idx].strip()):
                # Stop before a comment belonging to the next game section
                if (
                    out[idx].lstrip().startswith(";")
                    and idx + 1 < len(out)
                    and SECTION_RE.match(out[idx + 1].strip())
                ):
                    break
                final_lines.append(out[idx])
                idx += 1
            if final_lines and final_lines[-1].strip() != "":
                final_lines.append(eol)
            final_lines.extend(sc3u_block)
            inserted = True
            continue
        idx += 1

    if not inserted:
        if final_lines and final_lines[-1].strip() != "":
            final_lines.append(eol)
        final_lines.extend(sc3u_block)

    return "".join(final_lines)


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Configure cnc-ddraw's Apps/ddraw.ini for SimCity 3000 Unlimited."
    )
    parser.add_argument(
        "target",
        type=Path,
        help="Path to Apps/ddraw.ini or the SimCity 3000 Unlimited game directory.",
    )
    parser.add_argument(
        "--fps",
        type=int,
        default=-1,
        help="Render FPS cap for maxfps (-1 = auto screen refresh rate, or e.g. 144). Default: -1.",
    )
    args = parser.parse_args()

    ini_path = args.target
    if ini_path.is_dir():
        ini_path = ini_path / "Apps" / "ddraw.ini"
        if not ini_path.parent.is_dir():
            sys.exit(f"Error: Apps directory not found under {args.target}")

    if ini_path.is_file():
        original = ini_path.read_bytes().decode("utf-8", errors="replace")
    else:
        original = ""

    configured = configure_ini_text(original, fps=args.fps)
    ini_path.write_bytes(configured.encode("utf-8"))
    fps_desc = "auto (monitor refresh rate)" if args.fps == -1 else f"{args.fps} FPS"
    print(f"Configured {ini_path} ([ddraw] + [SC3U], renderer=direct3d9, maxfps={args.fps} [{fps_desc}])")


if __name__ == "__main__":
    main()
