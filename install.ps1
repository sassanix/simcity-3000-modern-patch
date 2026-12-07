<#
.SYNOPSIS
    SimCity 3000 Unlimited — Modern Patch & Setup Installer for Windows 10/11 (Steam & GOG).

.DESCRIPTION
    Patches your local SimCity 3000 Unlimited installation in-place (preserving .bak backups):
      - Apps\SC3U.exe:   Ultrawide/custom resolutions (>=640x480, %8==0) + 4GB LAA
      - Apps\AUDIO.DLL:  5 ambient sound engine bug fixes
      - AUDIO.INI & SEAPORT.FSC: Restored music tracks & 10 broken SFX links fixed
      - cnc-ddraw v7.1.0.0 (downloaded & SHA-256 verified) + [SC3U] Direct3D 9 preset
      - SC3K-ModernCamera v1.2.0 (downloaded & SHA-256 verified)
      - SC3K-ModernHotkeys v1.0.0 (downloaded & SHA-256 verified)

.PARAMETER GameDir
    Path to your 'SimCity 3000 Unlimited' installation folder (auto-detected if omitted).

.PARAMETER Fps
    Render FPS cap written to ddraw.ini (-1 = auto screen refresh rate, or e.g. 144). Default: -1.

.PARAMETER NoDownloads
    Skip downloading cnc-ddraw, SC3K-ModernCamera, and SC3K-ModernHotkeys (run local binary/config patchers only).

.PARAMETER SkipHotkeys
    Skip installing SC3K-ModernHotkeys.

.PARAMETER CacheDir
    Optional directory containing pre-downloaded cnc-ddraw.zip, SC3K-ModernCamera_1_2_0.zip, and SC3K-ModernHotkeys-win32.zip.

.PARAMETER Revert
    Restore original files from .bak backups and remove installed DLLs/ddraw.ini.

.EXAMPLE
    .\install.ps1

.EXAMPLE
    .\install.ps1 -GameDir "D:\Games\SimCity 3000 Unlimited" -Fps 144

.EXAMPLE
    .\install.ps1 -Revert
#>

[CmdletBinding()]
param(
    [string]$GameDir = "",
    [int]$Fps = -1,
    [switch]$NoDownloads,
    [switch]$SkipHotkeys,
    [string]$CacheDir = "",
    [switch]$Revert
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

$CncDdrawUrl       = "https://github.com/FunkyFr3sh/cnc-ddraw/releases/download/v7.1.0.0/cnc-ddraw.zip"
$CncDdrawZipSha256 = "0b13ab89a64c9918189b1dadd449ef6ed3cb3b7b19cabd96d8adbd95505bb908"
$CncDdrawDllSha256 = "85e0f7d530dfda134793a57cb3e76b0287dcc96892ee57162dd68f47283b03a9"

$ModernCamUrl       = "https://github.com/UncleUncleRj/SC3K-ModernCamera/releases/download/v1.2.0/SC3K-ModernCamera_1_2_0.zip"
$ModernCamZipSha256 = "41bb2ee7e71d0ba2e1a9d852a2bb24dd410114baa858d7037e2f286a15e6c4ee"
$ModernCamDllSha256 = "5d67e14d575192b3f13fdd286cf44fbd8fc9a2575ebc18c495e21da63000e0a8"

$ModernHotkeysUrl       = "https://github.com/sassanix/SC3K-ModernHotkeys/releases/download/v1.0.0/SC3K-ModernHotkeys-win32.zip"
$ModernHotkeysZipSha256 = "aba3648075bfc016b24e87169509549f0304456991721c8bf9c6ee666781e000"
$ModernHotkeysDllSha256 = "c44684df353a76f302fffde61f178649731da0a0231bc6c546e8db44e592f73f"

function Find-Python3 {
    $candidates = @(
        @{ Cmd = "py";      Prefix = @("-3") },
        @{ Cmd = "python";  Prefix = @() },
        @{ Cmd = "python3"; Prefix = @() }
    )
    foreach ($c in $candidates) {
        $exe = Get-Command $c.Cmd -ErrorAction SilentlyContinue
        if ($null -eq $exe) { continue }
        try {
            $out = & $exe.Source @($c.Prefix + @("--version")) 2>&1
            if ($LASTEXITCODE -eq 0 -and ($out -match "Python 3\.")) {
                return @{ Source = $exe.Source; Prefix = $c.Prefix }
            }
        } catch {
            continue
        }
    }
    return $null
}

function Invoke-Python {
    param(
        [hashtable]$Py,
        [string[]]$PyArgs
    )
    & $Py.Source @($Py.Prefix + $PyArgs)
    if ($LASTEXITCODE -ne 0) {
        throw "Python script failed with exit code $LASTEXITCODE."
    }
}

function Find-GameDir {
    if ($GameDir -ne "") {
        return $GameDir
    }

    $candidates = New-Object System.Collections.Generic.List[string]

    # 1. Steam registry + libraryfolders.vdf
    $steamPaths = New-Object System.Collections.Generic.List[string]
    foreach ($regPath in @(
        "HKCU:\Software\Valve\Steam",
        "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam",
        "HKLM:\SOFTWARE\Valve\Steam"
    )) {
        if (Test-Path $regPath) {
            $props = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue
            if ($props) {
                if ($props.PSObject.Properties["SteamPath"] -and $props.SteamPath) {
                    $steamPaths.Add($props.SteamPath)
                }
                if ($props.PSObject.Properties["InstallPath"] -and $props.InstallPath) {
                    $steamPaths.Add($props.InstallPath)
                }
            }
        }
    }

    foreach ($sp in @($steamPaths | Select-Object -Unique)) {
        if (-not $sp) { continue }
        $candidates.Add((Join-Path $sp "steamapps\common\SimCity 3000 Unlimited"))
        $vdf = Join-Path $sp "steamapps\libraryfolders.vdf"
        if (Test-Path $vdf) {
            $content = Get-Content -Path $vdf -Raw -ErrorAction SilentlyContinue
            if ($content) {
                foreach ($m in [regex]::Matches($content, '"path"\s+"([^"]+)"')) {
                    $libPath = $m.Groups[1].Value -replace '\\\\', '\'
                    $candidates.Add((Join-Path $libPath "steamapps\common\SimCity 3000 Unlimited"))
                }
            }
        }
    }

    # 2. GOG Galaxy registry entries
    foreach ($gogRoot in @(
        "HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games",
        "HKLM:\SOFTWARE\GOG.com\Games"
    )) {
        if (Test-Path $gogRoot) {
            Get-ChildItem -Path $gogRoot -ErrorAction SilentlyContinue | ForEach-Object {
                $p = Get-ItemProperty -Path $_.PSPath -ErrorAction SilentlyContinue
                if ($p -and $p.PSObject.Properties["gameName"] -and $p.gameName -like "*SimCity 3000*") {
                    if ($p.PSObject.Properties["path"] -and $p.path) {
                        $candidates.Add($p.path)
                    }
                }
            }
        }
    }

    # 3. Common fallback locations
    foreach ($fallback in @(
        "C:\Program Files (x86)\Steam\steamapps\common\SimCity 3000 Unlimited",
        "C:\Program Files\Steam\steamapps\common\SimCity 3000 Unlimited",
        "C:\GOG Games\SimCity 3000 Unlimited",
        "C:\Program Files (x86)\GOG Galaxy\Games\SimCity 3000 Unlimited"
    )) {
        $candidates.Add($fallback)
    }

    foreach ($cand in ($candidates | Select-Object -Unique)) {
        if ($cand -and (Test-Path (Join-Path $cand "Apps\SC3U.exe"))) {
            return $cand
        }
    }
    return ""
}

function Assert-Sha256 {
    param(
        [string]$Path,
        [string]$Expected
    )
    $actual = (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $Expected.ToLowerInvariant()) {
        throw "SHA-256 mismatch for $Path`n  expected: $Expected`n  actual:   $actual"
    }
}

function Get-ReleaseZip {
    param(
        [string]$Name,
        [string]$Url,
        [string]$ExpectedSha,
        [string]$TempDir
    )
    $dst = Join-Path $TempDir $Name
    if ($CacheDir -ne "" -and (Test-Path (Join-Path $CacheDir $Name))) {
        Write-Host "==> Using cached $Name from $CacheDir"
        Copy-Item -Path (Join-Path $CacheDir $Name) -Destination $dst -Force
    } else {
        Write-Host "==> Downloading $Name..."
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $Url -OutFile $dst -UseBasicParsing
    }
    Assert-Sha256 -Path $dst -Expected $ExpectedSha
    Write-Host "    Verified SHA-256 ($Name)"
    return $dst
}

$Py = Find-Python3
if ($null -eq $Py) {
    Write-Error @"
Python 3 is required to run the binary/config patcher scripts.
Install it with:
  winget install Python.Python.3
or from https://www.python.org/downloads/ and re-run .\install.ps1.
"@
    exit 1
}

$ResolvedGameDir = Find-GameDir
if ($ResolvedGameDir -eq "" -or -not (Test-Path (Join-Path $ResolvedGameDir "Apps\SC3U.exe"))) {
    Write-Error @"
Could not auto-detect 'SimCity 3000 Unlimited' (Apps\SC3U.exe not found).
Pass the path explicitly:
  .\install.ps1 -GameDir "C:\Path\To\SimCity 3000 Unlimited"
"@
    exit 1
}

Write-Host "==> Game directory: $ResolvedGameDir"

if ($Revert) {
    Write-Host "==> Reverting patches and removing third-party DLLs..."
    Invoke-Python -Py $Py -PyArgs @((Join-Path $ScriptDir "patchers\patch_sc3u.py"), "--revert", $ResolvedGameDir)
    Invoke-Python -Py $Py -PyArgs @((Join-Path $ScriptDir "patchers\patch_audio.py"), "--revert", $ResolvedGameDir)
    Invoke-Python -Py $Py -PyArgs @((Join-Path $ScriptDir "patchers\patch_configs.py"), "--revert", $ResolvedGameDir)
    foreach ($rel in @("Apps\SC3K-ModernCamera.dll", "Apps\SC3K-ModernHotkeys.dll", "Apps\ddraw.dll", "Apps\ddraw.ini")) {
        $p = Join-Path $ResolvedGameDir $rel
        if (Test-Path $p) {
            Remove-Item -Path $p -Force
            Write-Host "Removed $p"
        }
    }
    Write-Host "==> Revert complete."
    exit 0
}

# 1. Patch SC3U.exe
Write-Host "==> Patching Apps\SC3U.exe (Ultrawide + 4GB LAA)..."
Invoke-Python -Py $Py -PyArgs @((Join-Path $ScriptDir "patchers\patch_sc3u.py"), $ResolvedGameDir)

# 2. Patch AUDIO.DLL
if (Test-Path (Join-Path $ResolvedGameDir "Apps\AUDIO.DLL")) {
    Write-Host "==> Patching Apps\AUDIO.DLL (5 ambient sound engine fixes)..."
    Invoke-Python -Py $Py -PyArgs @((Join-Path $ScriptDir "patchers\patch_audio.py"), $ResolvedGameDir)
} else {
    Write-Warning "Apps\AUDIO.DLL not found; skipping audio DLL patch."
}

# 3. Patch AUDIO.INI & SEAPORT.FSC
Write-Host "==> Patching AUDIO.INI & SEAPORT.FSC..."
Invoke-Python -Py $Py -PyArgs @((Join-Path $ScriptDir "patchers\patch_configs.py"), $ResolvedGameDir)

# 4. Download & install cnc-ddraw v7.1.0.0, SC3K-ModernCamera v1.2.0, and SC3K-ModernHotkeys v1.0.0
$TempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("sc3u-modern-patch-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TempDir -Force | Out-Null

try {
    $AppsDir = Join-Path $ResolvedGameDir "Apps"
    if (-not $NoDownloads) {
        $ddrawZip = Get-ReleaseZip -Name "cnc-ddraw.zip" -Url $CncDdrawUrl -ExpectedSha $CncDdrawZipSha256 -TempDir $TempDir
        $ddrawOut = Join-Path $TempDir "cnc-ddraw"
        Expand-Archive -Path $ddrawZip -DestinationPath $ddrawOut -Force

        $ddrawDllDst = Join-Path $AppsDir "ddraw.dll"
        Copy-Item -Path (Join-Path $ddrawOut "ddraw.dll") -Destination $ddrawDllDst -Force
        Assert-Sha256 -Path $ddrawDllDst -Expected $CncDdrawDllSha256

        $ddrawIniDst = Join-Path $AppsDir "ddraw.ini"
        if (-not (Test-Path $ddrawIniDst)) {
            Copy-Item -Path (Join-Path $ddrawOut "ddraw.ini") -Destination $ddrawIniDst -Force
        }
        Invoke-Python -Py $Py -PyArgs @((Join-Path $ScriptDir "patchers\configure_ddraw.py"), $ResolvedGameDir, "--fps", "$Fps")

        $camZip = Get-ReleaseZip -Name "SC3K-ModernCamera_1_2_0.zip" -Url $ModernCamUrl -ExpectedSha $ModernCamZipSha256 -TempDir $TempDir
        $camOut = Join-Path $TempDir "moderncam"
        Expand-Archive -Path $camZip -DestinationPath $camOut -Force

        $camDllDst = Join-Path $AppsDir "SC3K-ModernCamera.dll"
        Copy-Item -Path (Join-Path $camOut "SC3K-ModernCamera.dll") -Destination $camDllDst -Force
        Assert-Sha256 -Path $camDllDst -Expected $ModernCamDllSha256

        if (-not $SkipHotkeys) {
            $hkZip = Get-ReleaseZip -Name "SC3K-ModernHotkeys-win32.zip" -Url $ModernHotkeysUrl -ExpectedSha $ModernHotkeysZipSha256 -TempDir $TempDir
            $hkOut = Join-Path $TempDir "modernhotkeys"
            Expand-Archive -Path $hkZip -DestinationPath $hkOut -Force

            $hkDllDst = Join-Path $AppsDir "SC3K-ModernHotkeys.dll"
            Copy-Item -Path (Join-Path $hkOut "SC3K-ModernHotkeys.dll") -Destination $hkDllDst -Force
            Assert-Sha256 -Path $hkDllDst -Expected $ModernHotkeysDllSha256

            $hkIniDst = Join-Path $AppsDir "SC3K-ModernHotkeys.ini"
            $hkIniSrc = Join-Path $hkOut "config\SC3K-ModernHotkeys.ini.example"
            if ((-not (Test-Path $hkIniDst)) -and (Test-Path $hkIniSrc)) {
                Copy-Item -Path $hkIniSrc -Destination $hkIniDst -Force
            }
            Write-Host "==> Installed cnc-ddraw v7.1.0.0, SC3K-ModernCamera v1.2.0 & SC3K-ModernHotkeys v1.0.0"
        } else {
            Write-Host "==> Installed cnc-ddraw v7.1.0.0 & SC3K-ModernCamera v1.2.0 (skipped SC3K-ModernHotkeys)"
        }
    } else {
        Write-Host "==> Skipping downloads (-NoDownloads)."
        if (Test-Path (Join-Path $AppsDir "ddraw.ini")) {
            Invoke-Python -Py $Py -PyArgs @((Join-Path $ScriptDir "patchers\configure_ddraw.py"), $ResolvedGameDir, "--fps", "$Fps")
        }
    }
} finally {
    if (Test-Path $TempDir) {
        Remove-Item -Path $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host @"

======================================================================
Installation complete!
======================================================================

Launch Options (Steam -> Properties -> Launch Options, or Windows shortcut Target):
  -intro:off -r3440x1440

Replace 3440x1440 with your monitor's resolution (any WxH >= 640x480 divisible by 8,
e.g. -r2560x1440, -r1920x1080, -r2560x1080, or -r2752x1152 for a slightly larger UI).

Optional visual shader on Windows:
  Install ReShade (https://reshade.me/) for Apps\SC3U.exe selecting Direct3D 9,
  then copy shaders\SC3000_HD.fx into reshade-shaders\Shaders\.

Note for Building Architect Plus (Apps\Baapp.exe):
  Temporarily move Apps\ddraw.dll aside if you run Baapp.exe.
"@
