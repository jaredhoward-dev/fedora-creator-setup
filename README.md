# fedora-creator-setup

Scripts that set up a Fedora workstation for content creation: recording,
video and photo editing, audio, 3D, captions and an offline AI voice. Run them
on a fresh install or an existing one. Every step checks what's already there,
so re-running is safe.

Tested target: Fedora Workstation 43 and 44 (GNOME). Other distros are refused.

**On Windows?** Use the [`windows` branch](../../tree/windows): the same
tools through winget and one PowerShell script.

## Quick start

```
git clone https://github.com/jaredhoward-dev/fedora-creator-setup.git
cd fedora-creator-setup
./setup.sh
```

It asks for your sudo password once. The whole run takes 20 to 40 minutes,
mostly downloads and the whisper.cpp build. At the end it lists anything left
to do by hand (for example, rebooting after an NVIDIA driver install).

## What you get

**Step 10: system base** (`scripts/10-base.sh`)

| What | Why |
|---|---|
| RPM Fusion repos | Codecs and drivers Fedora can't ship |
| Full `ffmpeg` | Fedora's `ffmpeg-free` can't encode H.264/HEVC/AAC, which most platforms want |
| NVIDIA driver + CUDA (NVIDIA GPUs only) | GPU rendering in Blender, hardware encoding in OBS |
| AMD freeworld VA-API (AMD GPUs only) | Hardware H.264/HEVC decode, so camera footage doesn't play black |
| Intel Arc power fix (Arc laptops only) | Lets the discrete GPU sleep when idle |
| Build tools | Needed for the whisper.cpp build |
| Removes `ibus-typing-booster` | It swallows the first Tab press after a pause |

**Step 20: creator apps** (`scripts/20-apps.sh`)

| Tool | Use it for | Installed as |
|---|---|---|
| OBS Studio | Screen and camera recording, streaming | Flatpak |
| Kdenlive | Video editing | Flatpak |
| GIMP | Photo editing | Flatpak |
| Audacity | Audio editing, voiceover cleanup | Flatpak |
| Blender | 3D, motion graphics, video editing | Official tarball in `/opt/blender` (keeps GPU rendering) |
| Inkscape | Vector graphics, thumbnails, logos | dnf |
| ImageMagick 7 | Batch resize, convert, crop (`magick`) | dnf |
| exiftool | Strip location and camera data before posting | dnf |
| SoX, FontForge, AVIF tools, Tesseract, digiKam, beets | Audio CLI, fonts, web images, OCR, photo and music libraries | dnf |
| whisper.cpp | Offline speech-to-text: captions and transcripts | Built from source in `/opt/whisper.cpp` |
| Kokoro TTS + `kokoro-say` | Offline text-to-speech voiceovers | Python venv in `~/.local/share/kokoro-tts` |

Skip parts of step 20 by setting a variable:

```
SKIP_WHISPER=1 SKIP_KOKORO=1 ./setup.sh --only 20
```

The flags are `SKIP_FLATPAKS`, `SKIP_BLENDER`, `SKIP_WHISPER` and `SKIP_KOKORO`.

## Using the command-line tools

**Captions from a video** (whisper.cpp wants 16 kHz mono WAV):

```
ffmpeg -i video.mp4 -ar 16000 -ac 1 audio.wav
whisper-cli -m ~/.local/share/whisper.cpp/models/ggml-large-v3-turbo-q5_0.bin -f audio.wav -osrt
```

That writes `audio.wav.srt`, which Kdenlive, YouTube and most platforms import.
On a laptop with two GPUs, the first device may be the slow integrated one: the
run's log lists each device, and `-dev 1` picks the second.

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

- dnf and Flatpak apps update with the rest of the system (`sudo dnf upgrade`,
  `flatpak update`, or GNOME Software).
- Blender, whisper.cpp and Kokoro are pinned. To upgrade one, change its
  `*_VERSION` line in `scripts/20-apps.sh` (or set the variable) and re-run
  `./setup.sh --only 20`. The new version installs beside the old one, and
  `/opt/<tool>/current` moves to it.

## Layout

```
setup.sh              runs the steps, prints what's left by hand
scripts/10-base.sh    system base
scripts/20-apps.sh    creator apps and tools
lib/common.sh         shared helpers (idempotent installs, /opt layout)
bin/kokoro-say        text-to-speech command
```

## License

MIT, see `LICENSE`.
