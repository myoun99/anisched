"""Lays the takes of site_films_test.dart on their stage and writes the home
page's films into the site:

    python3 tool/capture/site_films.py /path/to/anisched-site

media/clips/<lang>/<take>.mp4, .webp   a feature's film and its first picture
media/intro-<lang>.mp4, .webp          the loop at the top: some of the takes
media/phone-<lang>.mp4, .webp          three phones side by side
"""

import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
TAKES = ROOT / "build/site-films"
LANGS = ["ja", "ko", "en", "fr", "zhHans"]
WIDE, HIGH = 1600, 900
STAGE = (79, 91, 213)  # the app icon's ground
WINDOW, PHONE = (1440, 810), (390, 844)
INTRO = ["schedule-card", "plan-move", "plan-place", "add-range", "timer", "stats"]
PHONES = ["phone-today", "phone-plan", "phone-timer"]
CODEC = ["-c:v", "libx264", "-preset", "slow", "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-an"]


def run(*args):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *map(str, args)], check=True)


def rounded(size, radius):
    big = Image.new("L", (size[0] * 4, size[1] * 4), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * 4, fill=255)
    return big.resize(size, Image.LANCZOS)


def stage(name, size, places, radius):
    """The ground with the windows' shadows, and a window's rounded mask."""
    ground = Image.new("RGB", (WIDE, HIGH), STAGE)
    shade = Image.new("L", (WIDE, HIGH), 0)
    mask = rounded(size, radius)
    for x, y in places:
        shade.paste(110, (x, y + 10), mask)
    ground.paste((20, 24, 80), (0, 0), shade.filter(ImageFilter.GaussianBlur(20)))
    paths = TAKES / f"{name}-ground.png", TAKES / f"{name}-mask.png"
    ground.save(paths[0])
    mask.save(paths[1])
    return paths


def lay(takes, out, ground, mask, places):
    """The takes on their places, each held on its last picture to the end."""
    n = len(takes)
    parts = [f"[{n + 1}:v]format=gray,split={n}" + "".join(f"[m{i}]" for i in range(n))]
    last = f"{n}:v"
    for i, (x, y) in enumerate(places):
        # Tall phones run a little past the pixel grid of the mask: cut to it.
        parts.append(f"[{i}:v]format=rgba[a{i}];[a{i}][m{i}]alphamerge[w{i}]")
        parts.append(f"[{last}][w{i}]overlay={x}:{y}:eof_action=repeat[o{i}]")
        last = f"o{i}"
    length = max(seconds(t) for t in takes)
    run(
        *[a for t in takes for a in ("-i", t)],
        "-loop", 1, "-framerate", 30, "-i", ground,
        "-loop", 1, "-framerate", 30, "-i", mask,
        "-filter_complex", ";".join(parts), "-map", f"[{last}]",
        "-t", f"{length:.3f}", *CODEC, "-crf", 24, out,
    )
    poster(out)


def seconds(film):
    return float(subprocess.check_output(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(film)]))


def poster(film):
    run("-i", film, "-frames:v", 1, "-c:v", "libwebp", "-quality", 82, film.with_suffix(".webp"))


def chain(films, out):
    """The films one after another, each dissolving into the next."""
    parts, last, at = [], "0:v", 0.0
    for i, film in enumerate(films[1:], 1):
        at += seconds(films[i - 1]) - 0.4
        parts.append(f"[{last}][{i}:v]xfade=duration=0.4:offset={at:.3f}[x{i}]")
        last = f"x{i}"
    run(*[a for f in films for a in ("-i", f)], "-filter_complex", ";".join(parts),
        "-map", f"[{last}]", *CODEC, "-crf", 25, out)
    poster(out)


def main():
    media = Path(sys.argv[1]) / "media"
    langs = os.environ["LANGS"].split(",") if "LANGS" in os.environ else LANGS
    window_at = [((WIDE - WINDOW[0]) // 2, (HIGH - WINDOW[1]) // 2)]
    gap = 80
    left = (WIDE - 3 * PHONE[0] - 2 * gap) // 2
    phones_at = [(left + i * (PHONE[0] + gap), (HIGH - PHONE[1]) // 2) for i in range(3)]
    window = stage("window", WINDOW, window_at, 14)
    phone = stage("phone", PHONE, phones_at, 30)

    def one(job):
        job()

    jobs, then = [], []
    for lang in langs:
        clips = media / "clips" / lang
        clips.mkdir(parents=True, exist_ok=True)
        for take in sorted((TAKES / lang).glob("*.mp4")):
            if take.stem in PHONES:
                continue
            jobs.append(lambda t=take, o=clips / take.name: lay([t], o, *window, window_at))
        jobs.append(lambda l=lang: lay(
            [TAKES / l / f"{p}.mp4" for p in PHONES], media / f"phone-{l}.mp4", *phone, phones_at))
        then.append(lambda l=lang: chain(
            [media / "clips" / l / f"{c}.mp4" for c in INTRO], media / f"intro-{l}.mp4"))
    with ThreadPoolExecutor(3) as pool:
        list(pool.map(one, jobs))
        list(pool.map(one, then))


if __name__ == "__main__":
    main()
