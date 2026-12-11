"""kokoro-say: speak text into a WAV file with Kokoro TTS, fully offline.

    kokoro-say "Hello there" hello.wav
    kokoro-say -v am_michael -s 1.1 "Faster, deeper" out.wav
    kokoro-say --voices

Voices start with a language and gender: af_/am_ American English female/male,
bf_/bm_ British English. Posts that use this voice should carry each
platform's AI-generated or synthetic-media label.
"""

import argparse
import os
import sys
from pathlib import Path


def main() -> int:
    home = Path(os.environ.get("KOKORO_HOME") or Path(os.environ["LOCALAPPDATA"]) / "creator-setup" / "kokoro")
    models = home / "models"

    p = argparse.ArgumentParser(prog="kokoro-say", description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("-v", "--voice", default="af_heart")
    p.add_argument("-s", "--speed", type=float, default=1.0)
    p.add_argument("-l", "--lang", default="en-us")
    p.add_argument("--voices", action="store_true", help="list the voice names")
    p.add_argument("text", nargs="?")
    p.add_argument("out", nargs="?")
    a = p.parse_args()
    if not a.voices and not (a.text and a.out):
        p.error("give the text and an output .wav file, or --voices")

    import soundfile as sf
    from kokoro_onnx import Kokoro

    k = Kokoro(str(models / "kokoro-v1.0.onnx"), str(models / "voices-v1.0.bin"))
    if a.voices:
        print("\n".join(sorted(k.get_voices())))
        return 0
    samples, rate = k.create(a.text, voice=a.voice, speed=a.speed, lang=a.lang)
    sf.write(a.out, samples, rate)
    print(f"wrote {a.out} ({len(samples) / rate:.1f} s, voice {a.voice})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
