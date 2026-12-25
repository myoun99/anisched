"""Cuts the app's faces to the letters of the site's home page, a language a
file, into the site's fonts/:

    pip install fonttools brotli
    python3 tool/site/fonts.py /path/to/anisched-site

Run again whenever words in index.html or site.js change.
"""

import re
import sys
from html import unescape
from pathlib import Path

from fontTools import subset

ASSETS = Path(__file__).resolve().parents[2] / "assets/fonts"
LANGS = ["ja", "ko", "en", "fr", "zhHans"]
FACES = {
    "biz": ("BIZUDPGothic-Regular.ttf", "BIZUDPGothic-Bold.ttf", ["ja", "ko", "en", "fr"]),
    "nanum": ("NanumGothic-Regular.ttf", "NanumGothic-Bold.ttf", ["ko"]),
    "noto": ("NotoSansSC-Regular.otf", "NotoSansSC-Bold.otf", ["zhHans"]),
}


def letters(site, lang):
    """What [lang] may show: its own words, and those of no language."""
    page = (site / "index.html").read_text()
    script = (site / "site.js").read_text()
    # Dates and numbers are written by the page itself.
    seen = set(map(chr, range(0x20, 0x7F))) | set("年月日년월일éûà·•›▾©\u00a0")
    for plain, quoted in re.findall(rf"\b{lang}: (?:'([^']*)'|\"([^\"]*)\")", script):
        seen |= set(plain + quoted)
    for other in LANGS:
        if other != lang:
            page = re.sub(rf'<span data-lang="{other}">.*?</span>', "", page, flags=re.S)
    return seen | set(unescape(re.sub(r"<[^>]*>", "", page)))


def main():
    site = Path(sys.argv[1])
    out = site / "fonts"
    out.mkdir(exist_ok=True)
    for name, (regular, bold, langs) in FACES.items():
        for lang in langs:
            for weight, file in ((400, regular), (700, bold)):
                options = subset.Options(flavor="woff2", hinting=False, drop_tables=["meta"])
                font = subset.load_font(str(ASSETS / file), options)
                cut = subset.Subsetter(options)
                cut.populate(text="".join(letters(site, lang)))
                cut.subset(font)
                subset.save_font(font, str(out / f"{name}-{lang}-{weight}.woff2"), options)


if __name__ == "__main__":
    main()
