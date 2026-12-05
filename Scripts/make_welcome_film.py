"""Builds the app's welcome film from Ben's approved, locked mockup.

    python Scripts/make_welcome_film.py

Reads mockups/approved/welcome-film-2026-12-04.html and writes Sources/WelcomeFilm/welcome-film.html.
Only the frame around the film changes: the notes column, the drawn phone, its fake status bar and island go;
the screen fills the iPhone and sits under the real status bar; text can't be selected; "Get started" tells
the app instead of showing a browser alert. Every scene, word, picture, timing and colour is the approved file's,
and WelcomeFilmTests checks that the script is unchanged apart from that one line.
"""
import pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "mockups/approved/welcome-film-2026-12-04.html"
OUT = ROOT / "Sources/WelcomeFilm/welcome-film.html"

ALERT = "alert('Opens Free up. The scan has been running all along; Free up shows where it is.')"
START = "window.webkit.messageHandlers.film.postMessage('start')"

def build(html: str) -> str:
    def swap(old, new, count=1):
        nonlocal html
        assert html.count(old) == count, f"expected {count}x: {old[:70]}"
        html = html.replace(old, new)

    swap('<meta name="viewport" content="width=device-width, initial-scale=1">',
         '<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">')
    # The notes column beside the phone.
    html, n = re.subn(r'\n<div class="notes">.*?\n</div>\n', '\n', html, count=1, flags=re.S)
    assert n == 1
    # The real status bar replaces the drawn one; the scenes start the same 40 pt below it.
    swap('  <div class="island"></div>\n', '')
    swap('  <div class="status"><span>9:41</span><span>&#9679;&#9679;&#9679; &#9646;</span></div>\n', '')
    swap(ALERT, START)
    app_css = """
  /* The app: the screen is the whole iPhone, under the real status bar (Scripts/make_welcome_film.py). */
  html,body{width:100%;height:100%;overflow:hidden;background:var(--bg)}
  body{display:block;padding:0;min-height:0;-webkit-user-select:none;user-select:none;-webkit-touch-callout:none;-webkit-tap-highlight-color:transparent}
  .phone{width:100%;height:100%;border-radius:0;padding:0;box-shadow:none;background:var(--bg)}
  .screen{border-radius:0}
  .top{padding-top:calc(env(safe-area-inset-top) + 6px)}
  .scene{top:calc(env(safe-area-inset-top) + 40px)}
</style>"""
    swap("</style>", app_css)
    return html

if __name__ == "__main__":
    out = build(SRC.read_text(encoding="utf-8"))
    OUT.write_text(out, encoding="utf-8", newline="\n")
    print(f"wrote {OUT.relative_to(ROOT)} ({len(out):,} bytes)")
