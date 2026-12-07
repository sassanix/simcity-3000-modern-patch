#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CNC_DDRAW_URL="https://github.com/FunkyFr3sh/cnc-ddraw/releases/download/v7.1.0.0/cnc-ddraw.zip"
CNC_DDRAW_ZIP_SHA256="0b13ab89a64c9918189b1dadd449ef6ed3cb3b7b19cabd96d8adbd95505bb908"
CNC_DDRAW_DLL_SHA256="85e0f7d530dfda134793a57cb3e76b0287dcc96892ee57162dd68f47283b03a9"

MODERNCAM_URL="https://github.com/UncleUncleRj/SC3K-ModernCamera/releases/download/v1.2.0/SC3K-ModernCamera_1_2_0.zip"
MODERNCAM_ZIP_SHA256="41bb2ee7e71d0ba2e1a9d852a2bb24dd410114baa858d7037e2f286a15e6c4ee"
MODERNCAM_DLL_SHA256="5d67e14d575192b3f13fdd286cf44fbd8fc9a2575ebc18c495e21da63000e0a8"

MODERNHOTKEYS_URL="https://github.com/sassanix/SC3K-ModernHotkeys/releases/download/v1.0.0/SC3K-ModernHotkeys-win32.zip"
MODERNHOTKEYS_ZIP_SHA256="aba3648075bfc016b24e87169509549f0304456991721c8bf9c6ee666781e000"
MODERNHOTKEYS_DLL_SHA256="c44684df353a76f302fffde61f178649731da0a0231bc6c546e8db44e592f73f"

GAME_DIR=""
FPS="-1"
NO_DOWNLOADS=0
SKIP_HOTKEYS=0
SKIP_SHADER=0
REVERT=0
CACHE_DIR=""
SHADER_TARGET_DIR=""

usage() {
    cat <<'EOF'
Usage: ./install.sh [OPTIONS] [GAME_DIR]

Patches your local SimCity 3000 Unlimited installation in-place (preserving .bak backups):
  - SC3U.exe:   Ultrawide/custom resolutions (>=640x480, %8==0) + 4GB LAA
  - AUDIO.DLL:  5 ambient sound engine bug fixes
  - AUDIO.INI & SEAPORT.FSC: Restored music tracks & 10 broken SFX links fixed
  - cnc-ddraw v7.1.0.0 (downloaded & SHA-256 verified) + [SC3U] D3D9/DXVK preset
  - SC3K-ModernCamera v1.2.0 (downloaded & SHA-256 verified)
  - SC3K-ModernHotkeys v1.0.0 (downloaded & SHA-256 verified)
  - SC3000_HD.fx shader installed for Gamescope

Options:
  --game-dir PATH     Path to 'SimCity 3000 Unlimited' (auto-detected from Steam if omitted)
  --fps N             Render FPS cap in ddraw.ini (-1 = screen refresh rate, or e.g. 144). Default: -1
  --no-downloads      Skip downloading cnc-ddraw, SC3K-ModernCamera, and SC3K-ModernHotkeys (local patches only)
  --skip-hotkeys      Skip installing SC3K-ModernHotkeys
  --cache-dir PATH    Use pre-downloaded release zips from PATH instead of downloading
  --shader-dir PATH   Override Gamescope shader destination directory
  --skip-shader       Do not install SC3000_HD.fx into Gamescope's shader directory
  --revert            Restore .bak backups and remove installed DLLs/configs
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --game-dir)
            [[ $# -ge 2 ]] || { echo "Error: --game-dir requires a path." >&2; exit 1; }
            GAME_DIR="$2"
            shift 2
            ;;
        --fps)
            [[ $# -ge 2 ]] || { echo "Error: --fps requires an integer." >&2; exit 1; }
            FPS="$2"
            shift 2
            ;;
        --no-downloads)
            NO_DOWNLOADS=1
            shift
            ;;
        --skip-hotkeys)
            SKIP_HOTKEYS=1
            shift
            ;;
        --cache-dir)
            [[ $# -ge 2 ]] || { echo "Error: --cache-dir requires a path." >&2; exit 1; }
            CACHE_DIR="$2"
            shift 2
            ;;
        --shader-dir)
            [[ $# -ge 2 ]] || { echo "Error: --shader-dir requires a path." >&2; exit 1; }
            SHADER_TARGET_DIR="$2"
            shift 2
            ;;
        --skip-shader)
            SKIP_SHADER=1
            shift
            ;;
        --revert)
            REVERT=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "Error: Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
        *)
            if [[ -z "$GAME_DIR" ]]; then
                GAME_DIR="$1"
                shift
            else
                echo "Error: Unexpected argument: $1" >&2
                exit 1
            fi
            ;;
    esac
done

if ! command -v python3 >/dev/null 2>&1; then
    echo "Error: python3 is required to run the patcher scripts." >&2
    exit 1
fi

find_game_dir() {
    if [[ -n "$GAME_DIR" ]]; then
        echo "$GAME_DIR"
        return 0
    fi

    python3 - <<'PY'
import os
import pwd
import re
from pathlib import Path

homes: list[Path] = []
sudo_user = os.environ.get("SUDO_USER", "").strip()
if sudo_user and sudo_user != "root":
    try:
        homes.append(Path(pwd.getpwnam(sudo_user).pw_dir))
    except KeyError:
        pass
if Path.home() not in homes:
    homes.append(Path.home())

steam_roots: list[Path] = []
for home in homes:
    steam_roots.extend([
        home / ".local/share/Steam",
        home / ".steam/steam",
        home / ".steam/root",
        home / ".var/app/com.valvesoftware.Steam/.local/share/Steam",
    ])

libraries: list[Path] = []
seen: set[str] = set()

def add_lib(p: Path) -> None:
    key = str(p)
    if key not in seen:
        seen.add(key)
        libraries.append(p)

for root in steam_roots:
    add_lib(root)
    vdf = root / "steamapps/libraryfolders.vdf"
    if vdf.is_file():
        text = vdf.read_text(encoding="utf-8", errors="ignore")
        for m in re.finditer(r'"path"\s+"([^"]+)"', text):
            add_lib(Path(m.group(1).replace("\\\\", "/")))

for lib in libraries:
    cand = lib / "steamapps/common/SimCity 3000 Unlimited"
    if (cand / "Apps/SC3U.exe").is_file():
        print(cand)
        break
PY
}

RESOLVED_GAME_DIR="$(find_game_dir)"
if [[ -z "$RESOLVED_GAME_DIR" || ! -f "$RESOLVED_GAME_DIR/Apps/SC3U.exe" ]]; then
    echo "Error: Could not auto-detect 'SimCity 3000 Unlimited' (Apps/SC3U.exe not found)." >&2
    echo "Pass the path explicitly:" >&2
    echo "  $0 \"/path/to/steamapps/common/SimCity 3000 Unlimited\"" >&2
    exit 1
fi

echo "==> Game directory: $RESOLVED_GAME_DIR"

if [[ "$REVERT" -eq 1 ]]; then
    echo "==> Reverting patches and removing third-party DLLs..."
    python3 "$SCRIPT_DIR/patchers/patch_sc3u.py" --revert "$RESOLVED_GAME_DIR"
    python3 "$SCRIPT_DIR/patchers/patch_audio.py" --revert "$RESOLVED_GAME_DIR"
    python3 "$SCRIPT_DIR/patchers/patch_configs.py" --revert "$RESOLVED_GAME_DIR"
    for f in "Apps/SC3K-ModernCamera.dll" "Apps/SC3K-ModernHotkeys.dll" "Apps/ddraw.dll" "Apps/ddraw.ini"; do
        if [[ -f "$RESOLVED_GAME_DIR/$f" ]]; then
            rm -f "$RESOLVED_GAME_DIR/$f"
            echo "Removed $RESOLVED_GAME_DIR/$f"
        fi
    done
    echo "==> Revert complete. Remember to clear your Steam Launch Options if desired."
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

download_file() {
    local url="$1"
    local dst="$2"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 -o "$dst" "$url"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$dst" "$url"
    else
        echo "Error: Neither curl nor wget is installed. Install curl or pass --no-downloads / --cache-dir." >&2
        exit 1
    fi
}

verify_sha256() {
    local file="$1"
    local expected="$2"
    python3 - "$file" "$expected" <<'PY'
import hashlib, sys
path, expected = sys.argv[1], sys.argv[2].lower()
actual = hashlib.sha256(open(path, "rb").read()).hexdigest().lower()
if actual != expected:
    sys.exit(f"SHA-256 mismatch for {path}:\n  expected: {expected}\n  actual:   {actual}")
PY
}

extract_zip_member() {
    local zip_path="$1"
    local member="$2"
    local dst="$3"
    python3 - "$zip_path" "$member" "$dst" <<'PY'
import os, shutil, stat, sys, tempfile, zipfile
from pathlib import Path

zip_path, member, dst = sys.argv[1], sys.argv[2], Path(sys.argv[3])
wanted = member.replace("\\", "/").lstrip("./").lower()
with zipfile.ZipFile(zip_path, "r") as zf:
    resolved = None
    for info in zf.infolist():
        if info.is_dir():
            continue
        norm = info.filename.replace("\\", "/").lstrip("./").lower()
        if norm == wanted:
            resolved = info.filename
            break
    if resolved is None:
        wanted_base = Path(wanted).name
        for info in zf.infolist():
            if info.is_dir():
                continue
            if Path(info.filename.replace("\\", "/")).name.lower() == wanted_base:
                resolved = info.filename
                break
    if resolved is None:
        sys.exit(f"Member '{member}' not found in {zip_path}")

    dst.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{dst.name}.", suffix=".tmp", dir=str(dst.parent))
    tmp_path = Path(tmp_name)
    try:
        with zf.open(resolved, "r") as src, os.fdopen(fd, "wb") as out:
            shutil.copyfileobj(src, out)
        try:
            tmp_path.chmod(0o644)
        except OSError:
            pass
        if dst.exists():
            try:
                dst.chmod(dst.stat().st_mode | stat.S_IWUSR)
            except OSError:
                pass
        os.replace(tmp_path, dst)
    except Exception:
        tmp_path.unlink(missing_ok=True)
        raise
PY
}

fetch_release_zip() {
    local name="$1"
    local url="$2"
    local expected_sha="$3"
    local dst="$TMP_DIR/$name"

    if [[ -n "$CACHE_DIR" && -f "$CACHE_DIR/$name" ]]; then
        echo "==> Using cached $name from $CACHE_DIR"
        cp "$CACHE_DIR/$name" "$dst"
    else
        echo "==> Downloading $name..."
        download_file "$url" "$dst"
    fi

    verify_sha256 "$dst" "$expected_sha"
    echo "    Verified SHA-256 ($name)"
}

# 1. Patch SC3U.exe (Ultrawide + 4GB LAA)
echo "==> Patching Apps/SC3U.exe (Ultrawide + 4GB LAA)..."
python3 "$SCRIPT_DIR/patchers/patch_sc3u.py" "$RESOLVED_GAME_DIR"
chmod +x "$RESOLVED_GAME_DIR/Apps/SC3U.exe" 2>/dev/null || true

# 2. Patch AUDIO.DLL (5 ambient sound engine bugs)
if [[ -f "$RESOLVED_GAME_DIR/Apps/AUDIO.DLL" ]]; then
    echo "==> Patching Apps/AUDIO.DLL (5 ambient sound engine fixes)..."
    python3 "$SCRIPT_DIR/patchers/patch_audio.py" "$RESOLVED_GAME_DIR"
    chmod +x "$RESOLVED_GAME_DIR/Apps/AUDIO.DLL" 2>/dev/null || true
else
    echo "Warning: Apps/AUDIO.DLL not found; skipping audio DLL patch."
fi

# 3. Patch AUDIO.INI & SEAPORT.FSC
echo "==> Patching AUDIO.INI & SEAPORT.FSC..."
python3 "$SCRIPT_DIR/patchers/patch_configs.py" "$RESOLVED_GAME_DIR"

# 4. Install cnc-ddraw v7.1.0.0, SC3K-ModernCamera v1.2.0, and SC3K-ModernHotkeys v1.0.0
if [[ "$NO_DOWNLOADS" -eq 0 ]]; then
    fetch_release_zip "cnc-ddraw.zip" "$CNC_DDRAW_URL" "$CNC_DDRAW_ZIP_SHA256"
    extract_zip_member "$TMP_DIR/cnc-ddraw.zip" "ddraw.dll" "$RESOLVED_GAME_DIR/Apps/ddraw.dll"
    verify_sha256 "$RESOLVED_GAME_DIR/Apps/ddraw.dll" "$CNC_DDRAW_DLL_SHA256"
    chmod +x "$RESOLVED_GAME_DIR/Apps/ddraw.dll" 2>/dev/null || true

    if [[ ! -f "$RESOLVED_GAME_DIR/Apps/ddraw.ini" ]]; then
        extract_zip_member "$TMP_DIR/cnc-ddraw.zip" "ddraw.ini" "$RESOLVED_GAME_DIR/Apps/ddraw.ini"
    fi
    python3 "$SCRIPT_DIR/patchers/configure_ddraw.py" "$RESOLVED_GAME_DIR" --fps "$FPS"

    fetch_release_zip "SC3K-ModernCamera_1_2_0.zip" "$MODERNCAM_URL" "$MODERNCAM_ZIP_SHA256"
    extract_zip_member "$TMP_DIR/SC3K-ModernCamera_1_2_0.zip" "SC3K-ModernCamera.dll" "$RESOLVED_GAME_DIR/Apps/SC3K-ModernCamera.dll"
    verify_sha256 "$RESOLVED_GAME_DIR/Apps/SC3K-ModernCamera.dll" "$MODERNCAM_DLL_SHA256"
    chmod +x "$RESOLVED_GAME_DIR/Apps/SC3K-ModernCamera.dll" 2>/dev/null || true

    if [[ "$SKIP_HOTKEYS" -eq 0 ]]; then
        fetch_release_zip "SC3K-ModernHotkeys-win32.zip" "$MODERNHOTKEYS_URL" "$MODERNHOTKEYS_ZIP_SHA256"
        extract_zip_member "$TMP_DIR/SC3K-ModernHotkeys-win32.zip" "SC3K-ModernHotkeys.dll" "$RESOLVED_GAME_DIR/Apps/SC3K-ModernHotkeys.dll"
        verify_sha256 "$RESOLVED_GAME_DIR/Apps/SC3K-ModernHotkeys.dll" "$MODERNHOTKEYS_DLL_SHA256"
        chmod +x "$RESOLVED_GAME_DIR/Apps/SC3K-ModernHotkeys.dll" 2>/dev/null || true
        if [[ ! -f "$RESOLVED_GAME_DIR/Apps/SC3K-ModernHotkeys.ini" ]]; then
            extract_zip_member "$TMP_DIR/SC3K-ModernHotkeys-win32.zip" "config/SC3K-ModernHotkeys.ini.example" "$RESOLVED_GAME_DIR/Apps/SC3K-ModernHotkeys.ini"
        fi
        echo "==> Installed cnc-ddraw v7.1.0.0, SC3K-ModernCamera v1.2.0 & SC3K-ModernHotkeys v1.0.0"
    else
        echo "==> Installed cnc-ddraw v7.1.0.0 & SC3K-ModernCamera v1.2.0 (skipped SC3K-ModernHotkeys)"
    fi
else
    echo "==> Skipping downloads (--no-downloads)."
    if [[ -f "$RESOLVED_GAME_DIR/Apps/ddraw.ini" ]]; then
        python3 "$SCRIPT_DIR/patchers/configure_ddraw.py" "$RESOLVED_GAME_DIR" --fps "$FPS"
    fi
fi

# 5. Install Gamescope ReShade shader
if [[ "$SKIP_SHADER" -eq 0 ]]; then
    SHADER_DIR="${SHADER_TARGET_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/gamescope/reshade/Shaders}"
    mkdir -p "$SHADER_DIR"
    cp "$SCRIPT_DIR/shaders/SC3000_HD.fx" "$SHADER_DIR/SC3000_HD.fx"
    echo "==> Installed Gamescope shader: $SHADER_DIR/SC3000_HD.fx"
fi

if ! command -v gamescope >/dev/null 2>&1; then
    echo ""
    echo "NOTE: 'gamescope' is not installed. To use Gamescope scaling & shaders:"
    echo "  Fedora:        sudo dnf install gamescope"
    echo "  Arch / SteamOS: sudo pacman -S gamescope"
    echo "  Ubuntu/Debian: sudo apt install gamescope"
fi

FPS_HINT="$FPS"
if [[ "$FPS_HINT" == "-1" ]]; then
    FPS_HINT="144"
fi

cat <<LAUNCH

======================================================================
Installation complete!
======================================================================

Set one of these in Steam -> SimCity 3000 Unlimited -> Properties -> Launch Options
(replace 3440 / 1440 / ${FPS_HINT} with your monitor's resolution & refresh rate):

  1) Native Ultrawide + Crisp HD shader (Recommended):
     ENABLE_GAMESCOPE_WSI=0 WINEDLLOVERRIDES="ddraw=n,b" gamescope -W 3440 -H 1440 -r ${FPS_HINT} -w 3440 -h 1440 -f --reshade-effect SC3000_HD.fx --reshade-technique-idx 0 -- %command% -intro:off -r3440x1440

  2) Larger UI (2560x1080 SGSR upscaled to 3440x1440) + Crisp HD shader:
     ENABLE_GAMESCOPE_WSI=0 WINEDLLOVERRIDES="ddraw=n,b" gamescope -W 3440 -H 1440 -r ${FPS_HINT} -w 2560 -h 1080 -F sgsr --sharpness 5 -f --reshade-effect SC3000_HD.fx --reshade-technique-idx 0 -- %command% -intro:off -r2560x1080

  3) Without Gamescope (Proton direct):
     WINEDLLOVERRIDES="ddraw=n,b" %command% -intro:off -r3440x1440

Tip for 144 Hz / G-Sync / VRR monitors using Gamescope:
  Re-run with '--fps 144' (or your monitor's Hz) AND pass '-r 144' to gamescope
  so Gamescope reports your real refresh rate instead of defaulting to 60 Hz.
LAUNCH
