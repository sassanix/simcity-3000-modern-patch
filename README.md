# SimCity 3000 Unlimited — Modern Patch & HD Setup (Linux & Windows)

A clean, open-source patcher and setup suite for **SimCity 3000 Unlimited** (Steam, GOG, and Retail) on **Linux (Proton + Gamescope)** and **Windows 10/11**.

> **Legal / Copyright Notice:** This repository contains **zero EA/Maxis game files or copyrighted assets** and **zero compiled third-party binaries**. You must own a legitimate copy of SimCity 3000 Unlimited. All game patches are applied locally to your own installation (preserving `.bak` backups), and open-source third-party DLLs (`cnc-ddraw`, `SC3K-ModernCamera`, and `SC3K-ModernHotkeys`) are downloaded directly from their official GitHub Releases with strict SHA-256 verification.

---

## Features

| Component | Script / File | What It Does |
| :--- | :--- | :--- |
| **Ultrawide + 4GB LAA** | `patchers/patch_sc3u.py` | Unlocks arbitrary custom/ultrawide resolutions (`>= 640×480`, divisible by 8 — e.g. `3440×1440`, `2560×1440`, `2560×1080`, `3840×2160`) and enables the PE `LARGE_ADDRESS_AWARE` (4 GB) flag on `Apps/SC3U.exe`. |
| **Ambient Sound Engine Fixes** | `patchers/patch_audio.py` | Fixes **5 engine bugs** in `Apps/AUDIO.DLL` that silence city/zone/landfill ambience on modern OSes and Proton. |
| **Soundtrack & Broken SFX Fixes** | `patchers/patch_configs.py` | Restores *Concrete Jungle* (`0x13`), shows *SimCity 2000 Theme* (`0x0f`) in the checklist, fixes **10 broken SFX links** across `AUDIO.INI` and `SEAPORT.FSC`, and automatically enables *SIM Broadway* (`0x14`) if you supply `3KG2.XA`. |
| **DirectDraw → Direct3D 9 / DXVK** | `cnc-ddraw` v7.1.0.0 + `patchers/configure_ddraw.py` | Routes DirectDraw through D3D9 (DXVK/Vulkan under Proton, native D3D9 on Windows) with a tailored `[SC3U]` preset. Fixes Steam `F12` screenshot corruption, Alt+Tab, smooth map scrolling (`maxgameticks=60`), and high-refresh VRR/G-Sync flicker. |
| **Modern Camera Controls** | `SC3K-ModernCamera` v1.2.0 | Adds Mouse Wheel zoom, Middle-Mouse drag panning, WASD (+ Shift turbo) camera movement, and Q/E rotation. |
| **Modern Hotkeys & Ergonomics** | `SC3K-ModernHotkeys` v1.0.0 | Adds `Space` Pause, `1`–`4` Direct Speeds, `Z`/`X`/`C` smart R/C/I zoning cycling (restores zoning keys displaced by WASD!), `Tab`/`` ` `` Underground views, `F5` Quick-Save, `F11` UI toggle, `F12` Steam screenshot guard, and `Mouse4`/`Mouse5` Cancel/Bulldoze. *(Pass `--skip-hotkeys` / `-SkipHotkeys` to opt out.)* |
| **Visual Enhancement Shader** | `shaders/SC3000_HD.fx` | Self-contained Gamescope / ReShade shader with 3 presets: `SC3K_CrispHD`, `SC3K_Smooth2D`, and `SC3K_RetroCRT` (contrast-adaptive sharpening, 16-bit RGB565 debanding, gentle vibrance). |

> **Want even more optional plugins?** See [`simcity-3000-modern-suite`](https://github.com/sassanix/simcity-3000-modern-suite) for an interactive component-picker installer that also includes `SC3K-LiveHUD`, `SC3K-SmartMayor`, and `SC3K-CustomMusic`.

---

## Linux Quick Install (Steam / Proton + Gamescope)

### Prerequisites
- `python3` and `curl` (or `wget`)
- Optional (recommended for scaling & shaders): **Gamescope**
  - Fedora: `sudo dnf install gamescope`
  - Arch / SteamOS: `sudo pacman -S gamescope`
  - Ubuntu / Debian: `sudo apt install gamescope`

### Install
```bash
git clone https://github.com/sassanix/simcity-3000-modern-patch.git
cd simcity-3000-modern-patch

# Auto-detects Steam / Flatpak Steam / custom Steam libraries:
./install.sh

# Recommended for 144 Hz / high-refresh monitors using Gamescope (prevents 60 Hz G-Sync flicker):
./install.sh --fps 144
```

You can also pass a custom game directory explicitly:
```bash
./install.sh "/path/to/steamapps/common/SimCity 3000 Unlimited" --fps 144
```

### Steam Launch Options (Linux)
In Steam → right-click **SimCity 3000 Unlimited** → **Properties → General → Launch Options**:

*(Replace `3440` / `1440` / `144` with your monitor's native width, height, and refresh rate.)*

- **Native 3440×1440 + Crisp HD shader (Recommended):**
  ```text
  ENABLE_GAMESCOPE_WSI=0 WINEDLLOVERRIDES="ddraw=n,b" gamescope -W 3440 -H 1440 -r 144 -w 3440 -h 1440 -f --reshade-effect SC3000_HD.fx --reshade-technique-idx 0 -- %command% -intro:off -r3440x1440
  ```
- **Slightly larger UI (`2752×1152` SGSR upscaled to `3440×1440`, ~1.25× UI):**
  ```text
  ENABLE_GAMESCOPE_WSI=0 WINEDLLOVERRIDES="ddraw=n,b" gamescope -W 3440 -H 1440 -r 144 -w 2752 -h 1152 -F sgsr --sharpness 5 -f --reshade-effect SC3000_HD.fx --reshade-technique-idx 0 -- %command% -intro:off -r2752x1152
  ```
- **Larger UI (`2560×1080` SGSR upscaled to `3440×1440`, ~1.34× UI):**
  ```text
  ENABLE_GAMESCOPE_WSI=0 WINEDLLOVERRIDES="ddraw=n,b" gamescope -W 3440 -H 1440 -r 144 -w 2560 -h 1080 -F sgsr --sharpness 5 -f --reshade-effect SC3000_HD.fx --reshade-technique-idx 0 -- %command% -intro:off -r2560x1080
  ```
- **Largest UI (`1720×720` 2× integer-scaled to `3440×1440` + Smooth 2D shader):**
  ```text
  ENABLE_GAMESCOPE_WSI=0 WINEDLLOVERRIDES="ddraw=n,b" gamescope -W 3440 -H 1440 -r 144 -w 1720 -h 720 -S integer -F pixel -f --reshade-effect SC3000_HD.fx --reshade-technique-idx 1 -- %command% -intro:off -r1720x720
  ```
- **Standard 16:9 example (e.g. `2560×1440` @ 144 Hz):**
  ```text
  ENABLE_GAMESCOPE_WSI=0 WINEDLLOVERRIDES="ddraw=n,b" gamescope -W 2560 -H 1440 -r 144 -w 2560 -h 1440 -f --reshade-effect SC3000_HD.fx --reshade-technique-idx 0 -- %command% -intro:off -r2560x1440
  ```
- **Without Gamescope (Proton direct):**
  ```text
  WINEDLLOVERRIDES="ddraw=n,b" %command% -intro:off -r3440x1440
  ```

> **Notes for Linux / NVIDIA / Wayland:**
> - `WINEDLLOVERRIDES="ddraw=n,b"` is required so Proton loads `Apps/ddraw.dll` (`cnc-ddraw`) instead of Wine's built-in `ddraw`.
> - `ENABLE_GAMESCOPE_WSI=0` avoids a Gamescope WSI Vulkan crash on NVIDIA GPUs under Wayland.
> - **G-Sync / VRR flicker:** Gamescope's virtual display defaults to `60 Hz` unless you pass `-r <Hz>` (e.g. `-r 144`). Matching `-r 144` with `./install.sh --fps 144` eliminates 60 Hz VRR flicker while keeping `maxgameticks=60` for normal scroll speed. If a VA/OLED monitor still shows VRR brightness flicker, add a desktop Window Rule disabling Adaptive Sync for `gamescope`.

---

## Windows 10 / 11 Quick Install (Steam or GOG)

All patched files and DLLs are native Windows x86 and work directly on Windows 10/11 (Windows loads `Apps\ddraw.dll` automatically — no `WINEDLLOVERRIDES` or `gamescope` required).

### Prerequisites
- **Python 3** (used to run the patcher scripts):
  ```powershell
  winget install Python.Python.3
  ```

### Install
Open **PowerShell** in the cloned/downloaded repository folder and run:
```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Or specify your game folder and/or refresh rate cap explicitly:
```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -GameDir "C:\GOG Games\SimCity 3000 Unlimited" -Fps 144
```

### Launch Options / Shortcut (Windows)
- **Steam:** Right-click **SimCity 3000 Unlimited** → **Properties → General → Launch Options**:
  ```text
  -intro:off -r3440x1440
  ```
- **GOG / Desktop Shortcut:** Add `-intro:off -r3440x1440` to the end of the shortcut's **Target** field (after the closing quote).
- Replace `3440x1440` with any resolution `>= 640x480` where both width and height are divisible by 8 (e.g. `-r2560x1440`, `-r1920x1080`, `-r2560x1080`, `-r2752x1152`).

### Optional Visual Shader on Windows
`shaders/SC3000_HD.fx` uses standard self-contained ReShade FX syntax:
1. Install [ReShade](https://reshade.me/) for `Apps\SC3U.exe` and select **Direct3D 9** (since `cnc-ddraw` renders through Direct3D 9).
2. Copy `shaders\SC3000_HD.fx` into `Apps\reshade-shaders\Shaders\`.
3. Press `Home` in-game to enable `SC3K_CrispHD`, `SC3K_Smooth2D`, or `SC3K_RetroCRT`.

> **Building Architect Plus (`Apps\Baapp.exe`) note:** If you launch the standalone Building Architect Plus editor on Windows, temporarily move `Apps\ddraw.dll` aside while using `Baapp.exe`.

---

## Camera Controls (`SC3K-ModernCamera`)

- **Mouse Wheel** — Zoom in / out
- **Middle Mouse (M3) + Drag** — Grab and pan the map smoothly
- **WASD** — Pan camera (hold **Shift** for turbo speed)
- **Q / E** — Rotate camera
- **Live configuration (`Ctrl+Alt+Shift+C` cheat prompt):**
  - `ModernCamera` — toggle between Modern and Classic camera modes
  - `ModernZoom`, `ModernPan`, `ModernWASD`, `ModernQE` — toggle individual features
  - `InvertQE`, `InvertM3Pan` — invert rotation or middle-mouse drag direction
  - `WASDMoveSpeed 1.0`, `WASDTurboAmt 100`, `WASDZoomRatio 1:2` — tune speeds
  - `ModernCameraReset` — restore defaults

---

## Modern Hotkeys (`SC3K-ModernHotkeys`)

Designed to pair cleanly with `SC3K-ModernCamera` (restoring the R/C/I zoning shortcuts displaced by WASD camera movement):

- **`Space`** — Pause / Resume simulation
- **`1` / `2` / `3` / `4`** — Direct simulation speeds (Turtle / Llama / Cheetah / African Swallow); **`5`** Pause
- **`Z` / `X` / `C`** — Smart Residential / Commercial / Industrial density cycling (tap repeatedly to cycle Light → Medium → Dense; **`Shift+Z/X/C`** for Dense directly)
- **`Tab` / `` ` ``** — Cycle Underground views (Surface ↔ Pipes ↔ Subway)
- **`Home`** — Center camera on City Home
- **`F5`** — Quick-Save city (replaces stock *"Start New City"*)
- **`F11`** — Toggle UI panels
- **`F12`** — Blocked (stops stock SC3K from hiding the toolbar every time you take a Steam screenshot)
- **`Mouse4` / `Mouse5`** — Cancel active tool / Bulldoze (configurable in `Apps/SC3K-ModernHotkeys.ini`)
- **Live configuration (`Ctrl+Alt+Shift+C` cheat prompt):** `ModernHotkeys`, `HotkeysPreset <modern|wasd_minimal|classic>`, `HotkeysBlockF12`, `HotkeysRightClick`, `HotkeysList`, `HotkeysReload`, `HotkeysHelp`

---

## Shader Presets (`SC3000_HD.fx`)

Select via `--reshade-technique-idx N` in Gamescope (or in the ReShade overlay on Windows):
- **`0` (`SC3K_CrispHD`)** — AMD CAS-inspired contrast-adaptive sharpening + 16-bit RGB565 debanding + gentle vibrance/contrast *(Recommended)*
- **`1` (`SC3K_Smooth2D`)** — Isometric diagonal edge-smoothing (protects bitmap UI text) + 16-bit debanding + gentle vibrance
- **`2` (`SC3K_RetroCRT`)** — Subtle late-90s Trinitron-style CRT scanlines and phosphor warmth

---

## Technical Details

### 1. `Apps/SC3U.exe` (`patchers/patch_sc3u.py`)
- **`ClampOrSnapResolution`:** Patched to `ret 8; nop` (`c2 08 00 90`) so custom/ultrawide resolutions are not snapped back to stock 4:3 dimensions.
- **`IsResolutionSupported`:** Replaced with an x86 routine accepting any resolution where `width >= 640`, `height >= 480`, `width % 8 == 0`, and `height % 8 == 0`.
- **4 GB LAA:** Sets `IMAGE_FILE_LARGE_ADDRESS_AWARE` (`0x0020`) in the PE File Header `Characteristics` and recalculates the PE Optional Header checksum.
- *Note on UI scaling:* SimCity 3000 renders fixed-pixel UI bitmaps (`MAIN.IXF`) and bitmap fonts (`MAIN9.FBF` / `MAIN10.FBF`) directly into a single 16-bit software framebuffer, so UI size scales inversely with the game's internal resolution (`-rWxH`). Use Gamescope SGSR/integer scaling (or a slightly lower `-r` resolution) if you want larger UI elements on 1440p/4K screens.

### 2. `Apps/AUDIO.DLL` (`patchers/patch_audio.py`)
Fixes 5 verified bugs in the 184,320-byte Steam/GOG/Retail `AUDIO.DLL` using a 168-byte code cave in `.text` padding (`0x1001fc30..0x1001fcd7`, zero `.reloc` collisions):
1. **Uninitialized stack byte (`0x1000fa04`):** Replaces `cmp BYTE PTR [ebp+0xb], 0` with `test eax, eax; nop; nop` so newly created ambient clips are not destroyed immediately on zero-filled stacks.
2. **Startup race condition (`0x10004fc3`, `0x100093de`, `0x10009448`, `0x10009573`):** Tracks a deferred start flag in unused struct padding (`[esi+0x7f]`) when the "city running" message (`0x0413`/`0x0420`) arrives before the city pointer (`0x040e`).
3. **Landfill (`Garbage.fsc`, slot 14) & `normTotal == 0` (`0x10008549`, `0x1000ac2c`):** Enables slot 14 in zone normalization and jumps to `0x1000ac98` on `normTotal == 0` so 0-density zones fade out cleanly while construction ambience still plays.
4. **Voice count truncation (`0x1000e601`, `0x1000e64c`):** Rounds `GetMinVoices()` and `GetMaxVoices()` up (`(n * density + 99) / 100`, clamped to each `.fsc` bank's authored min/max) instead of truncating down to `0` voices when a zone covers `< 34%` of the viewport.
5. **NULL pointer crash guards (`0x10009cc5`, `0x10009f2c`):** Guards `UndergroundLoop` and `Zoom4Loop` against NULL pointers before virtual calls.

### 3. `AUDIO.INI` & `SEAPORT.FSC` (`patchers/patch_configs.py`)
- Fixes 9 broken SFX paths in `AUDIO.INI`:
  - `160="HumanResponseCheerB2"` (removes trailing tab)
  - `82="Zoom5Loop"` → `Sfx\Zones\AMBLP5.WAV`
  - `83="Zoom3Loop"` → `Sfx\Zones\Zoom3\ZM3LOOP.WAV`
  - `0x108="BuildingChurch"` → `Sfx\Buildings\GChurch.xa`
  - `0x10a="BuildingDefenseContractor"` (removes stray tab in path)
  - `0x185="CityHall"` → `Sfx\Buildings\cityhalg.xa`
  - `0x187="Firedispatch"` → `Sfx\Interface\Firedisg.xa`
  - `0x188="Policedispatch"` → `Sfx\Interface\Poldisg.xa`
  - `0x18a="Playground"` → `Sfx\Buildings\play.xa`
- Restores soundtrack entries with unique, non-colliding IDs:
  - `0x13="Concrete Jungle"` (`Music\3kp5m.xa`, included with the game)
  - `0x0f="SimCity 2000 Theme"` (`in song list = 1`, included with the game)
  - `0x14="SIM Broadway"` (`Music\3kg2.xa`) — **enabled automatically only if you place `3KG2.XA` (from an original SimCity 3000 copy) into `Apps/Res/Sound/MUSIC/`** and run the patcher.
- Fixes `laploop.xa` → `laploop.wav` in `SEAPORT.FSC` to match `LAPLOOP.WAV` on disk.

---

## Running Patchers Individually & Reverting

Every patcher supports standalone use (and `--check` / `--revert`):
```bash
python3 patchers/patch_sc3u.py --check "/path/to/SimCity 3000 Unlimited"
python3 patchers/patch_audio.py --check "/path/to/SimCity 3000 Unlimited"
python3 patchers/patch_configs.py "/path/to/SimCity 3000 Unlimited"
python3 patchers/configure_ddraw.py "/path/to/SimCity 3000 Unlimited" --fps 144
```

To revert all patches and remove installed DLLs/configs:
- **Linux:** `./install.sh --revert`
- **Windows:** `.\install.ps1 -Revert`
- *(Or use Steam's **Verify integrity of game files** and clear Launch Options.)*

---

## Expected SHA-256 Checksums (Steam Edition)

| File | SHA-256 |
| :--- | :--- |
| Original Steam `Apps/SC3U.exe` | `38781bc3c0041a71e9055a490bede08e0e5393380782b9f593fdc89136b7c8af` |
| Patched `Apps/SC3U.exe` | `94edbad50bde310ce5bf2abfae31d2a99633248ab0b0bb9c85cdd2c0ee200872` |
| Original Steam `Apps/AUDIO.DLL` | `5165dd5137807863147df5f07b9152c9a7e9e3e485cd056a1b62cade29884714` |
| Patched `Apps/AUDIO.DLL` | `eb21241097876481261d659616bfb137e7f1c7d2f1604c0230b45b44dfea3a45` |
| Patched `SEAPORT.FSC` | `fd9acc7ed8c7113f324a705d77f20dc21ce9fa8762269ec545297085a8437b95` |
| `cnc-ddraw` v7.1.0.0 `ddraw.dll` | `85e0f7d530dfda134793a57cb3e76b0287dcc96892ee57162dd68f47283b03a9` |
| `SC3K-ModernCamera` v1.2.0 `SC3K-ModernCamera.dll` | `5d67e14d575192b3f13fdd286cf44fbd8fc9a2575ebc18c495e21da63000e0a8` |
| `SC3K-ModernHotkeys` v1.0.0 `SC3K-ModernHotkeys.dll` | `c44684df353a76f302fffde61f178649731da0a0231bc6c546e8db44e592f73f` |

---

## Third-Party Credits & Licenses

- Original scripts, patchers, and `SC3000_HD.fx` shader in this repository are licensed under the [MIT License](LICENSE).
- **[cnc-ddraw](https://github.com/FunkyFr3sh/cnc-ddraw)** (v7.1.0.0) by FunkyFr3sh — downloaded directly from upstream GitHub Releases during installation (see upstream repository for license).
- **[SC3K-ModernCamera](https://github.com/UncleUncleRj/SC3K-ModernCamera)** (v1.2.0) by UncleUncleRj (built on [sc3k-gzcom-dll](https://github.com/0xC0000054/sc3k-gzcom-dll) by 0xC0000054, LGPL-2.1+) — downloaded directly from upstream GitHub Releases during installation.
- **[SC3K-ModernHotkeys](https://github.com/sassanix/SC3K-ModernHotkeys)** (v1.0.0) (built on [sc3k-gzcom-dll](https://github.com/0xC0000054/sc3k-gzcom-dll) by 0xC0000054, LGPL-2.1+) — downloaded directly from GitHub Releases during installation.
- *SimCity 3000 Unlimited* is a trademark of Electronic Arts / Maxis. This project is an unofficial community patcher and is not affiliated with or endorsed by EA or Maxis.
