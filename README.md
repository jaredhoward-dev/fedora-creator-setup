# fedora-creator-setup: Windows

This is the **`windows` branch**: the same creator toolkit as `main`, for
Windows 10 and 11. One PowerShell script installs the apps through winget and
sets up offline captions (whisper.cpp) and an offline AI voice (Kokoro). Every
step checks what's already there, so re-running is safe. The Fedora version is
on [`main`](../../tree/main).

## Quick start

1. Download the ZIP:
   https://github.com/jaredhoward-dev/fedora-creator-setup/archive/refs/heads/windows.zip
2. Right-click it, choose **Extract All**, and open the extracted
   `fedora-creator-setup-windows` folder.
3. Click the address bar of that folder, type `powershell`, press Enter, and run:

```
powershell -ExecutionPolicy Bypass -File .\setup.ps1
```

With git instead: `git clone -b windows https://github.com/jaredhoward-dev/fedora-creator-setup.git`.

Some installers ask for administrator approval (a Windows prompt); say yes.
The first run downloads a few GB and takes 15 to 30 minutes. When it ends,
open a **new** terminal so the new commands are on your PATH.

It needs `winget`, which Windows 10 and 11 include as "App Installer". If
`winget` isn't found, install App Installer from the Microsoft Store.

## What you get

| Tool | Use it for |
|---|---|
| OBS Studio | Screen and camera recording, streaming |
| Kdenlive | Video editing |
| GIMP | Photo editing |
| Audacity | Audio editing, voiceover cleanup |
| Blender | 3D, motion graphics, video editing |
| Inkscape | Vector graphics, thumbnails, logos |
| ImageMagick | Batch resize, convert, crop (`magick`) |
| FFmpeg | Convert and cut video from the command line |
| ExifTool | Strip location and camera data before posting |
| SoX, Tesseract OCR | Audio from the command line, text from images |
| whisper.cpp | Offline speech-to-text: captions and transcripts |
| Kokoro TTS + `kokoro-say` | Offline text-to-speech voiceovers |

The apps come from winget, so they update with `winget upgrade --all`.
whisper.cpp, its model and Kokoro go in `%LOCALAPPDATA%\creator-setup` and are
checked against pinned SHA-256 hashes. On a PC with an NVIDIA GPU, whisper.cpp
uses the CUDA build (about 700 MB); otherwise the CPU build.

Options:

```
.\setup.ps1 -Skip Whisper,Kokoro          # apps only
.\setup.ps1 -Skip Apps                    # just captions and voice
.\setup.ps1 -AppIds OBSProject.OBSStudio  # just one app from the list
.\setup.ps1 -WhisperBuild cpu             # CPU build even with NVIDIA
```

## Using the command-line tools

**Captions from a video** (whisper.cpp wants 16 kHz mono WAV):

```
ffmpeg -i video.mp4 -ar 16000 -ac 1 audio.wav
whisper-cli -m "$env:LOCALAPPDATA\creator-setup\whisper\models\ggml-large-v3-turbo-q5_0.bin" -f audio.wav -osrt
```

That writes `audio.wav.srt`, which Kdenlive, YouTube and most platforms import.

**A voiceover from text:**

```
kokoro-say "Welcome back to the channel." intro.wav
kokoro-say --voices
kokoro-say -v am_michael -s 1.1 "A different voice, a bit faster." line2.wav
```

Platforms ask you to label AI-generated voices: turn on the AI or
synthetic-media label when you post anything using it.

**Strip location data from photos before posting:**

```
exiftool -all= -overwrite_original photo.jpg
```

## Updating

- Apps: `winget upgrade --all`.
- whisper.cpp and Kokoro are pinned at the top of `setup.ps1`. To upgrade, change
  the pin and its SHA-256, then re-run `setup.ps1`.

## Layout

```
setup.ps1            installs everything; safe to re-run
bin/kokoro-say.cmd   the kokoro-say command
bin/kokoro_say.py    what it runs, inside the Kokoro venv
```

## License

MIT, see `LICENSE`.
