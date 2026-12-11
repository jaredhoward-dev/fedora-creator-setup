<#
.SYNOPSIS
  Set up a Windows 10/11 PC for content creation. Safe to re-run.

.DESCRIPTION
  Apps (winget): OBS Studio, Kdenlive, GIMP, Audacity, Blender, Inkscape,
  ImageMagick, FFmpeg, ExifTool, SoX, Tesseract OCR.
  whisper.cpp: prebuilt release (CUDA build on NVIDIA PCs, CPU build
  otherwise) plus its model, for offline captions.
  Kokoro TTS: a Python venv plus model files, and the kokoro-say command.

  Everything outside winget goes under %LOCALAPPDATA%\creator-setup and is
  checked against a pinned SHA-256.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\setup.ps1

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\setup.ps1 -Skip Whisper,Kokoro
#>
[CmdletBinding()]
param(
  # Parts to leave out: Apps, Whisper, Kokoro.
  [ValidateSet('Apps', 'Whisper', 'Kokoro')]
  [string[]] $Skip = @(),

  # Install only these winget IDs from the app list (default: all of them).
  [string[]] $AppIds = @(),

  # whisper.cpp build: auto picks CUDA when an NVIDIA GPU is present.
  [ValidateSet('auto', 'cpu', 'cuda')]
  [string] $WhisperBuild = 'auto',

  # whisper model name (ggml-<name>.bin). Other models skip the hash check.
  [string] $WhisperModel = 'large-v3-turbo-q5_0',

  # A Python 3.11 to 3.14 for Kokoro. Default: the py launcher's 3.13, else
  # winget installs Python 3.13 for this user.
  [string] $Python = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# --- Pins -------------------------------------------------------------------
# whisper.cpp publishes Windows binaries under build tags; b5454 is the build
# of the v1.9.5 release. Digests from the GitHub release assets.
$WhisperTag = 'b5454'
$WhisperZips = @{
  cpu  = @{ Name = 'whisper-bin-x64.zip'; Sha256 = '6ba69e3482d7826214f90a6a9c84ca07782aec1e1d0c6a7c30c994fd5d816ccb' }
  cuda = @{ Name = 'whisper-bin-win-cuda-12.4.0-x64.zip'; Sha256 = 'afef0b881c500958921c3f5523b50e59ee2ec9b6f5cbd25b324c51ed308a957a' }
}
$WhisperModelSha256 = @{
  'large-v3-turbo-q5_0' = '394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2'
}
$KokoroPackages = @('kokoro-onnx==0.4.7', 'onnxruntime==1.32.0', 'soundfile==0.14.0')
$KokoroModelRelease = 'model-files-v1.0'
$KokoroFiles = @{
  'kokoro-v1.0.onnx' = '7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5'
  'voices-v1.0.bin'  = 'bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d'
}
$Apps = [ordered]@{
  'OBSProject.OBSStudio'      = 'OBS Studio (recording, streaming)'
  'KDE.Kdenlive'              = 'Kdenlive (video editing)'
  'GIMP.GIMP.3'               = 'GIMP (photo editing)'
  'Audacity.Audacity'         = 'Audacity (audio editing)'
  'BlenderFoundation.Blender' = 'Blender (3D, motion graphics)'
  'Inkscape.Inkscape'         = 'Inkscape (vector graphics)'
  'ImageMagick.ImageMagick'   = 'ImageMagick (magick)'
  'Gyan.FFmpeg'               = 'FFmpeg'
  'OliverBetz.ExifTool'       = 'ExifTool (photo metadata)'
  'ChrisBagwell.SoX'          = 'SoX (audio CLI)'
  'UB-Mannheim.TesseractOCR'  = 'Tesseract OCR'
}

$Root = Join-Path $env:LOCALAPPDATA 'creator-setup'
$BinDir = Join-Path $Root 'bin'
$Manual = [System.Collections.Generic.List[string]]::new()

# --- Helpers ----------------------------------------------------------------
function Write-Section([string] $Text) { Write-Host "`n=== $Text ===" -ForegroundColor Cyan }
function Write-Ok([string] $Text) { Write-Host "OK   $Text" -ForegroundColor Green }
function Write-Skip([string] $Text) { Write-Host "  skip: $Text" -ForegroundColor DarkGray }

function Get-Download([string] $Url, [string] $Dest, [string] $Sha256) {
  $part = "$Dest.part"
  & curl.exe -fsSL --retry 3 -o $part $Url
  if ($LASTEXITCODE -ne 0) { throw "download failed: $Url" }
  if ($Sha256) {
    $got = (Get-FileHash -Algorithm SHA256 $part).Hash.ToLower()
    if ($got -ne $Sha256) {
      Remove-Item $part -Force
      throw "SHA-256 mismatch for $Url (got $got, want $Sha256)"
    }
  }
  Move-Item $part $Dest -Force
}

# Invoke-Quiet { native command } — run it with stderr dropped. Windows
# PowerShell 5.1 turns redirected native stderr into a terminating error when
# $ErrorActionPreference is Stop, so drop the preference for the call.
# $LASTEXITCODE is still set afterwards.
function Invoke-Quiet([scriptblock] $Block) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { & $Block 2>$null } finally { $ErrorActionPreference = $old }
}

function Add-UserPath([string] $Dir) {
  $user = [Environment]::GetEnvironmentVariable('Path', 'User')
  $parts = @($user -split ';' | Where-Object { $_ })
  if ($parts -notcontains $Dir) {
    [Environment]::SetEnvironmentVariable('Path', (($parts + $Dir) -join ';'), 'User')
    Write-Ok "added $Dir to your PATH (new terminals see it)"
  }
  if (($env:Path -split ';') -notcontains $Dir) { $env:Path = "$env:Path;$Dir" }
}

function Test-WingetInstalled([string] $Id) {
  $out = Invoke-Quiet { winget list --id $Id --exact --accept-source-agreements --disable-interactivity }
  return ($LASTEXITCODE -eq 0) -and ($out -match [regex]::Escape($Id))
}

function Install-WingetApp([string] $Id, [string] $Label) {
  if (Test-WingetInstalled $Id) { Write-Skip "$Label already installed"; return }
  Write-Host "installing $Label ($Id)"
  & winget install --id $Id --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
  if ($LASTEXITCODE -ne 0 -and -not (Test-WingetInstalled $Id)) {
    Write-Warning "$Label failed to install (winget exit $LASTEXITCODE); re-run setup.ps1 or install it by hand"
    $Manual.Add("Install $Label by hand: winget install --id $Id --exact")
  } else {
    Write-Ok "$Label installed"
  }
}

# --- Apps -------------------------------------------------------------------
New-Item -ItemType Directory -Force -Path $Root, $BinDir | Out-Null

if ($Skip -contains 'Apps') {
  Write-Section 'Apps (winget)'; Write-Skip '-Skip Apps'
} else {
  Write-Section 'Apps (winget)'
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw "winget not found. Install 'App Installer' from the Microsoft Store, then re-run."
  }
  foreach ($id in @($Apps.Keys)) {
    if ($AppIds.Count -and $AppIds -notcontains $id) { continue }
    Install-WingetApp $id $Apps[$id]
  }
}

# --- whisper.cpp --------------------------------------------------------------
if ($Skip -contains 'Whisper') {
  Write-Section 'whisper.cpp'; Write-Skip '-Skip Whisper'
} else {
  Write-Section "whisper.cpp ($WhisperTag)"
  $build = $WhisperBuild
  if ($build -eq 'auto') {
    $nvidia = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'NVIDIA' }
    $build = if ($nvidia) { 'cuda' } else { 'cpu' }
  }
  $zip = $WhisperZips[$build]
  $dir = Join-Path $Root "whisper\$WhisperTag-$build"
  $cli = Get-ChildItem -Path $dir -Recurse -Filter 'whisper-cli.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cli) {
    Write-Skip "whisper.cpp $WhisperTag ($build) already at $dir"
  } else {
    Write-Host "downloading $($zip.Name) (the CUDA build is about 700 MB)"
    $zipPath = Join-Path $Root $zip.Name
    Get-Download "https://github.com/ggml-org/whisper.cpp/releases/download/$WhisperTag/$($zip.Name)" $zipPath $zip.Sha256
    Expand-Archive -Path $zipPath -DestinationPath $dir -Force
    Remove-Item $zipPath -Force
    $cli = Get-ChildItem -Path $dir -Recurse -Filter 'whisper-cli.exe' | Select-Object -First 1
    if (-not $cli) { throw "whisper-cli.exe not found in $($zip.Name)" }
    Write-Ok "whisper.cpp $WhisperTag ($build) installed to $dir"
  }
  # A stable folder on PATH, pointing at the current build.
  $current = Join-Path $Root 'whisper\current'
  if (Test-Path $current) { (Get-Item $current).Delete() }
  New-Item -ItemType Junction -Path $current -Target $cli.DirectoryName | Out-Null
  Add-UserPath $current

  $models = Join-Path $Root 'whisper\models'
  New-Item -ItemType Directory -Force -Path $models | Out-Null
  $model = Join-Path $models "ggml-$WhisperModel.bin"
  if (Test-Path $model) {
    Write-Skip "whisper model $WhisperModel already downloaded"
  } else {
    Write-Host "downloading whisper model $WhisperModel"
    Get-Download "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$WhisperModel.bin" $model $WhisperModelSha256[$WhisperModel]
    Write-Ok "whisper model saved to $model"
  }
}

# --- Kokoro TTS -------------------------------------------------------------
if ($Skip -contains 'Kokoro') {
  Write-Section 'Kokoro TTS'; Write-Skip '-Skip Kokoro'
} else {
  Write-Section 'Kokoro TTS'
  $kHome = Join-Path $Root 'kokoro'
  $venvPy = Join-Path $kHome 'venv\Scripts\python.exe'
  $want = ($KokoroPackages[0] -split '==')[1]
  $have = if (Test-Path $venvPy) { Invoke-Quiet { & $venvPy -I -c "import importlib.metadata as m; print(m.version('kokoro-onnx'))" } } else { '' }
  if ($have -eq $want) {
    Write-Skip "kokoro-onnx $want already in $kHome\venv"
  } else {
    if (-not $Python) {
      $hasPy = $false
      if (Get-Command py -ErrorAction SilentlyContinue) {
        Invoke-Quiet { py -3.13 -c 'import sys' } | Out-Null
        $hasPy = ($LASTEXITCODE -eq 0)
      }
      if ($hasPy) {
        $Python = (& py -3.13 -c 'import sys; print(sys.executable)').Trim()
      } else {
        Install-WingetApp 'Python.Python.3.13' 'Python 3.13'
        $Python = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313\python.exe'
      }
    }
    if (-not (Test-Path $Python)) { throw "Python not found at $Python; pass -Python <path to python.exe>" }
    & $Python -m venv (Join-Path $kHome 'venv')
    if ($LASTEXITCODE -ne 0) { throw 'creating the Kokoro venv failed' }
    & $venvPy -m pip install -q @KokoroPackages
    if ($LASTEXITCODE -ne 0) { throw 'pip install for Kokoro failed' }
    Write-Ok "kokoro-onnx $want installed in $kHome\venv"
  }
  $kModels = Join-Path $kHome 'models'
  New-Item -ItemType Directory -Force -Path $kModels | Out-Null
  foreach ($name in $KokoroFiles.Keys) {
    $dest = Join-Path $kModels $name
    if (Test-Path $dest) { Write-Skip "Kokoro file $name already downloaded"; continue }
    Get-Download "https://github.com/thewh1teagle/kokoro-onnx/releases/download/$KokoroModelRelease/$name" $dest $KokoroFiles[$name]
    Write-Ok "Kokoro file $name downloaded"
  }
  foreach ($f in 'kokoro_say.py', 'kokoro-say.cmd') {
    Copy-Item (Join-Path $PSScriptRoot "bin\$f") (Join-Path $BinDir $f) -Force
  }
  Add-UserPath $BinDir
  Write-Ok 'kokoro-say ready'
}

# --- Done -------------------------------------------------------------------
Write-Section 'Done'
if ($Manual.Count) {
  Write-Warning 'Left for you to do by hand:'
  $Manual | ForEach-Object { Write-Host "  [ ] $_" }
} else {
  Write-Ok 'Nothing left to do by hand. Open a new terminal so PATH changes apply.'
}
