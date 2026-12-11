#!/usr/bin/env bash
# Step 20: content-creation apps and tools.
#
# - Flathub, then Flatpaks: OBS Studio, Kdenlive, GIMP, Audacity
# - dnf: ImageMagick, Inkscape, SoX, FontForge, AVIF tools, exiftool,
#   Tesseract OCR, digiKam, beets, poppler-utils
# - Blender (official tarball, /opt/blender): GPU rendering with CUDA/OptiX
# - whisper.cpp (source build, Vulkan, /opt/whisper.cpp): local speech-to-text
#   for captions and transcripts, plus its model
# - Kokoro TTS (Python venv in ~/.local/share/kokoro-tts): local text-to-speech
#
# Skip a part with SKIP_FLATPAKS=1, SKIP_BLENDER=1, SKIP_WHISPER=1 or
# SKIP_KOKORO=1. Idempotent: safe to re-run. Bump a *_VERSION pin and re-run
# to upgrade that tool.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/../lib/common.sh"
require_fedora
require_sudo

want() { [ "${1:-0}" != "1" ]; }   # want "$SKIP_X" → true unless SKIP_X=1

section "Flathub remote"
# Fedora ships Flathub added but disabled; plain `flatpak remotes` hides
# disabled remotes, so check with --show-disabled and enable it.
flathub_opts="$(flatpak remotes --show-disabled --columns=name,options 2>/dev/null | awk '$1 == "flathub" {print $2}')"
if [ -z "$flathub_opts" ]; then
  sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  ok "flathub added"
elif printf '%s' "$flathub_opts" | grep -q disabled; then
  sudo flatpak remote-modify --enable flathub
  ok "flathub enabled"
else
  skip "flathub already configured"
fi

if want "${SKIP_FLATPAKS:-0}"; then
  section "Creator apps (Flatpak)"
  flatpak_install com.obsproject.Studio       # screen + camera recording, streaming
  flatpak_install org.kde.kdenlive            # video editing
  flatpak_install org.gimp.GIMP               # photo editing
  flatpak_install org.audacityteam.Audacity   # audio editing
else
  section "Creator apps (Flatpak)"; skip "SKIP_FLATPAKS=1"
fi

section "Image, audio and media CLI tools (dnf)"
# ImageMagick 7: use `magick`, not the old `convert`.
# Inkscape: vector editing; also exports SVG to PNG headless.
# SoX: audio conversion and effects from the command line.
# FontForge: font editing. libavif-tools: avifenc/avifdec for web images.
# exiftool: read or strip photo metadata (GPS!) before posting.
# Tesseract: OCR. digiKam: photo library. beets: music library tagging.
# poppler-utils: pdftotext/pdftoppm.
dnf_install ImageMagick inkscape sox fontforge libavif-tools \
  perl-Image-ExifTool tesseract tesseract-langpack-eng digikam beets poppler-utils

if want "${SKIP_BLENDER:-0}"; then
section "Blender (official tarball → /opt/blender)"
# Not dnf (Fedora's build has no CUDA/OptiX) and not Flatpak (the sandbox
# blocks the host's CUDA libraries). The blender.org tarball runs natively.
# Newer releases: download.blender.org/release/
BLENDER_VERSION="${BLENDER_VERSION:-5.1.2}"
BLENDER_MAJOR_MINOR="${BLENDER_VERSION%.*}"
BLENDER_DIR="$(opt_dir blender "$BLENDER_VERSION")"
BLENDER_LINK="$(opt_current blender)"
if [ -x "$BLENDER_DIR/blender" ]; then
  skip "blender $BLENDER_VERSION already at $BLENDER_DIR"
else
  tmp=$(mktemp -d)
  curl -fsSL "https://download.blender.org/release/Blender${BLENDER_MAJOR_MINOR}/blender-${BLENDER_VERSION}-linux-x64.tar.xz" \
    -o "$tmp/blender.tar.xz"
  tar -xJf "$tmp/blender.tar.xz" -C "$tmp/"
  opt_place "$tmp/blender-${BLENDER_VERSION}-linux-x64" "$BLENDER_DIR"
  rm -rf "$tmp"
  ok "blender $BLENDER_VERSION installed to $BLENDER_DIR"
fi
opt_activate blender "$BLENDER_VERSION"
opt_link_bin blender "$BLENDER_LINK/blender"

# Menu entry and icon for every user. Exec uses the stable link, so a
# version bump needs no edit.
BLENDER_ICON=/usr/local/share/icons/hicolor/scalable/apps/blender.svg
if ! cmp -s "$BLENDER_LINK/blender.svg" "$BLENDER_ICON"; then
  sudo install -D -m 644 "$BLENDER_LINK/blender.svg" "$BLENDER_ICON"
  ok "blender icon installed"
fi
BLENDER_DESKTOP=/usr/local/share/applications/blender.desktop
if grep -qxF "Exec=$BLENDER_LINK/blender %f" "$BLENDER_DESKTOP" 2>/dev/null; then
  skip "blender menu entry already installed"
else
  sudo install -d -m 755 /usr/local/share/applications
  sudo tee "$BLENDER_DESKTOP" >/dev/null << DESKTOP
[Desktop Entry]
Name=Blender
GenericName=3D modeler
Comment=3D modeling, animation, rendering and post-production
Exec=$BLENDER_LINK/blender %f
Icon=blender
Terminal=false
Type=Application
PrefersNonDefaultGPU=true
Categories=Graphics;3DGraphics;
MimeType=application/x-blender;
StartupWMClass=Blender
DESKTOP
  sudo chmod 644 "$BLENDER_DESKTOP"
  sudo update-desktop-database /usr/local/share/applications/ 2>/dev/null || true
  ok "blender menu entry installed"
fi
else
  section "Blender"; skip "SKIP_BLENDER=1"
fi

if want "${SKIP_WHISPER:-0}"; then
section "whisper.cpp (source build, Vulkan → /opt/whisper.cpp)"
# Local speech-to-text for captions and transcripts. Fedora's whisper-cpp
# package has no whisper-cli, so it's built from source. The Vulkan backend
# runs on NVIDIA, AMD and Intel GPUs without the CUDA toolkit.
# The build takes several minutes and a few GB of RAM.
# Newer releases: github.com/ggml-org/whisper.cpp/releases
WHISPER_CPP_VERSION="${WHISPER_CPP_VERSION:-v1.9.5}"
WHISPER_MODEL="${WHISPER_MODEL:-large-v3-turbo-q5_0}"
if [ "$WHISPER_MODEL" = large-v3-turbo-q5_0 ]; then
  WHISPER_MODEL_SHA256="${WHISPER_MODEL_SHA256:-394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2}"
fi
WHISPER_PREFIX="$(opt_dir whisper.cpp "$WHISPER_CPP_VERSION")"
if [ -x "$WHISPER_PREFIX/bin/whisper-cli" ]; then
  skip "whisper.cpp $WHISPER_CPP_VERSION already at $WHISPER_PREFIX"
else
  dnf_install vulkan-headers vulkan-loader-devel glslc spirv-headers-devel
  # Build on disk, not in /tmp: on Fedora /tmp is RAM, and this build's
  # intermediate files can fill it. -j4 caps peak memory.
  mkdir -p "$HOME/.cache"
  tmp=$(mktemp -d "$HOME/.cache/whisper-build.XXXXXX")
  mkdir -p "$tmp/tmp"
  ( export TMPDIR="$tmp/tmp"
    git clone --depth 1 --branch "$WHISPER_CPP_VERSION" https://github.com/ggml-org/whisper.cpp "$tmp/src"
    cmake -S "$tmp/src" -B "$tmp/src/build" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$WHISPER_PREFIX" \
      -DCMAKE_INSTALL_RPATH="$WHISPER_PREFIX/lib64;$WHISPER_PREFIX/lib" \
      -DGGML_VULKAN=ON \
      -DWHISPER_BUILD_TESTS=OFF
    cmake --build "$tmp/src/build" -j4
    DESTDIR="$tmp/stage" cmake --install "$tmp/src/build" )
  opt_place "$tmp/stage$WHISPER_PREFIX" "$WHISPER_PREFIX"
  rm -rf "$tmp"
  ok "whisper.cpp $WHISPER_CPP_VERSION installed to $WHISPER_PREFIX"
fi
opt_activate whisper.cpp "$WHISPER_CPP_VERSION"
for f in "$WHISPER_PREFIX"/bin/*; do
  opt_link_bin "$(basename "$f")" "$(opt_current whisper.cpp)/bin/$(basename "$f")"
done

# The model is per-user data (about 550 MB for the default).
whisper_models="$HOME/.local/share/whisper.cpp/models"
model_file="$whisper_models/ggml-${WHISPER_MODEL}.bin"
if [ -f "$model_file" ]; then
  skip "whisper model $WHISPER_MODEL already downloaded"
else
  mkdir -p "$whisper_models"
  curl -fsSL -o "$model_file.part" \
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-${WHISPER_MODEL}.bin"
  if [ -n "${WHISPER_MODEL_SHA256:-}" ]; then
    echo "$WHISPER_MODEL_SHA256  $model_file.part" | sha256sum -c --quiet
  fi
  mv "$model_file.part" "$model_file"
  ok "whisper model $WHISPER_MODEL downloaded to $whisper_models"
fi
else
  section "whisper.cpp"; skip "SKIP_WHISPER=1"
fi

if want "${SKIP_KOKORO:-0}"; then
section "Kokoro TTS (venv → ~/.local/share/kokoro-tts)"
# Kokoro-82M (Apache-2.0) through kokoro-onnx (MIT): CPU only, no network
# once the model is downloaded. kokoro-onnx is pinned at 0.4.7 because 0.6.x
# requires Python < 3.14, and Fedora 43+ ships 3.14.
KOKORO_ONNX_VERSION="${KOKORO_ONNX_VERSION:-0.4.7}"
KOKORO_ONNXRUNTIME_VERSION="${KOKORO_ONNXRUNTIME_VERSION:-1.32.0}"
KOKORO_SOUNDFILE_VERSION="${KOKORO_SOUNDFILE_VERSION:-0.14.0}"
KOKORO_MODEL_RELEASE="${KOKORO_MODEL_RELEASE:-model-files-v1.0}"
kokoro_home="${KOKORO_HOME:-$HOME/.local/share/kokoro-tts}"
kokoro_venv="$kokoro_home/venv"
kokoro_models="$kokoro_home/models"
installed_ver="$("$kokoro_venv/bin/python" -I -c 'import importlib.metadata as m; print(m.version("kokoro-onnx"))' 2>/dev/null || true)"
if [ "$installed_ver" = "$KOKORO_ONNX_VERSION" ]; then
  skip "kokoro-onnx $KOKORO_ONNX_VERSION already in $kokoro_venv"
else
  mkdir -p "$kokoro_home"
  python3 -m venv "$kokoro_venv"
  "$kokoro_venv/bin/python" -m pip install -q \
    "kokoro-onnx==$KOKORO_ONNX_VERSION" \
    "onnxruntime==$KOKORO_ONNXRUNTIME_VERSION" \
    "soundfile==$KOKORO_SOUNDFILE_VERSION"
  ok "kokoro-onnx $KOKORO_ONNX_VERSION installed in $kokoro_venv"
fi
mkdir -p "$kokoro_models"
for entry in "kokoro-v1.0.onnx 7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5" \
             "voices-v1.0.bin bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d"; do
  name="${entry%% *}" sha="${entry##* }"
  if [ -f "$kokoro_models/$name" ]; then
    skip "Kokoro file $name already downloaded"
  else
    curl -fsSL -o "$kokoro_models/$name.part" \
      "https://github.com/thewh1teagle/kokoro-onnx/releases/download/${KOKORO_MODEL_RELEASE}/$name"
    echo "$sha  $kokoro_models/$name.part" | sha256sum -c --quiet
    mv "$kokoro_models/$name.part" "$kokoro_models/$name"
    ok "Kokoro file $name downloaded"
  fi
done

# kokoro-say: a small command around the venv (see bin/kokoro-say).
mkdir -p "$HOME/.local/bin"
if cmp -s "$SCRIPT_DIR/../bin/kokoro-say" "$HOME/.local/bin/kokoro-say"; then
  skip "kokoro-say already in ~/.local/bin"
else
  install -m 755 "$SCRIPT_DIR/../bin/kokoro-say" "$HOME/.local/bin/kokoro-say"
  ok "kokoro-say installed to ~/.local/bin"
fi
else
  section "Kokoro TTS"; skip "SKIP_KOKORO=1"
fi

ok "Step 20 (creator apps) done."
