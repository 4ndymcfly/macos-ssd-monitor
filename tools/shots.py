#!/usr/bin/env python3
"""Regenerates the README screenshots from the real output of the scripts.

    python3 tools/shots.py

Needs Google Chrome. The disks are the made-up ones of tests/mock.
"""
import html, os, re, shutil, subprocess, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
CW, CH = 9, 19  # cell size in px
THEMES = {"dark": ("#14121f", "#e5e7eb", "#3f4657")}
SGR = re.compile(r"\x1b\[([\d;:]*)m|\x1b\][^\a\x1b]*(?:\a|\x1b\\)|\x1b\[[\d;?]*[A-Za-z]")
BASIC = ["#1f2330", "#f87171", "#4ade80", "#fbbf24", "#60a5fa", "#a78bfa", "#22d3ee", "#e5e7eb"]


def spans(text):
    """ANSI text -> HTML, with every non-ASCII character pinned to its cell."""
    fg = bg = None
    bold = dim = False
    out = []
    pos = 0

    def put(s):
        if not s:
            return
        css = "".join([f"color:{fg};" if fg else "", f"background:{bg};" if bg else "",
                       "font-weight:700;" if bold else "", "opacity:.62;" if dim else ""])
        body = "".join(html.escape(c) if ord(c) < 127 or c == "\n" else f"<i>{c}</i>" for c in s)
        out.append(f'<span style="{css}">{body}</span>' if css else body)

    for m in SGR.finditer(text):
        put(text[pos:m.start()])
        pos = m.end()
        if m.group(1) is None:
            continue
        p = [int(x or 0) for x in re.split("[;:]", m.group(1))]
        i = 0
        while i < len(p):
            c = p[i]
            if c == 0:
                fg = bg = None
                bold = dim = False
            elif c == 1:
                bold = True
            elif c == 2:
                dim = True
            elif c in (38, 48) and p[i + 1:i + 2] == [2]:
                color = "#%02x%02x%02x" % tuple(p[i + 2:i + 5])
                if c == 38:
                    fg = color
                else:
                    bg = color
                i += 4
            elif 30 <= c <= 37:
                fg = BASIC[c - 30]
            i += 1
    put(text[pos:])
    return "".join(out)


def page(text, theme, title):
    back, ink, edge = THEMES[theme]
    lines = text.split("\n")
    cols = max(len(SGR.sub("", l)) for l in lines)
    w, h = cols * CW + 36, len(lines) * CH + 36 + 34
    return f"""<!doctype html><meta charset=utf-8><style>
*{{margin:0;box-sizing:border-box}} body{{background:transparent;width:{w}px;height:{h}px}}
.win{{width:{w}px;height:{h}px;background:{back};border:1px solid {edge};border-radius:12px;overflow:hidden}}
.bar{{height:34px;display:flex;align-items:center;gap:8px;padding:0 14px;font:12px -apple-system,Helvetica;color:{edge}}}
.bar b{{width:12px;height:12px;border-radius:50%}} .bar span{{flex:1;text-align:center;margin-right:52px;color:{ink};opacity:.55}}
pre{{padding:8px 18px;font:15px/{CH}px Menlo;color:{ink};white-space:pre}} pre,pre *{{letter-spacing:0}}
pre{{font-size:{CW / 0.60205:.4f}px}} i{{display:inline-block;width:{CW}px;height:{CH}px;vertical-align:top;font-style:normal;overflow:visible;white-space:nowrap}}
</style><div class=win><div class=bar><b style="background:#ff5f57"></b><b style="background:#febc2e"></b><b style="background:#28c840"></b><span>{title}</span></div><pre>{spans(text)}</pre></div>""", w, h


def shoot(src, dst, theme, title="macOS SSD Monitor", scale=2):
    doc, w, h = page(Path(src).read_text(), theme, title)
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp) / "p.html"
        f.write_text(doc)
        subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", f"--user-data-dir={tmp}/c",
                        "--default-background-color=00000000", f"--force-device-scale-factor={scale}",
                        f"--window-size={w},{h}", f"--screenshot={dst}", f.as_uri()],
                       check=True, capture_output=True, timeout=60)


def history(path, disk):
    """Twelve weeks of made-up records."""
    rows = [",".join("disk_name,timestamp,date,power_on_hours,power_cycles,unsafe_shutdowns,temperature,temp_sensor1,temp_sensor2,"
                     "percentage_used,available_spare,data_written_gb,data_read_gb,media_errors,error_log_entries,smart_status".split(","))]
    temps = [38, 41, 44, 52, 47, 42]
    for i, t in enumerate(temps):
        date = f"2026-{10 + i // 3}-{(i % 3) * 10 + 1:02d} 09:00:00"
        rows.append(f"INTERNAL,0,{date},{300 + i * 20},{600 + i * 9},6,{t - 8},,,1,100,{8600 + i * 170},15000,0,0,PASSED")
        rows.append(f"{disk},0,{date},{900 + i * 70},{280 + i * 6},{3 + i // 4},{t},{t},{t + 7},{1 + i // 4},100,{3600 + i * 260},7000,0,0,PASSED")
    path.parent.mkdir(parents=True)
    path.write_text("\n".join(rows) + "\n")


def main():
    OUT.mkdir(exist_ok=True)
    render("en", "", "Speed test", "Summary", "Photos", "Backup")
    render("es", "-es", "Test de velocidad", "Resumen", "Fotos", "Copias")


def render(lang, suffix, first, last, photos, backup):
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        shutil.copytree(ROOT / "tests/mock", tmp / "mock", symlinks=True)
        mock = tmp / "mock/mock"  # same disks, with their names in this language
        mock.write_text(mock.read_text().replace("Photos", photos).replace("Backup", backup)
                        .replace(f'["{backup}"]', '["Backup"]'))
        for name in (photos, backup):
            (tmp / "vol" / name).mkdir(parents=True)
        history(tmp / "data/logs/ssd-history.csv", photos.upper())
        env = {**os.environ, "PATH": f"{tmp}/mock:{os.environ['PATH']}", "MOCK_ROOT": str(tmp / "vol"),
               "SSD_MONITOR_DATA": str(tmp / "data"), "SSD_MONITOR_LANG": lang, "SCENE": "normal"}

        def run(name, command, title=None):
            out = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True, timeout=30).stdout
            out = out.replace(str(tmp / "vol"), "/Volumes").strip("\n")
            (tmp / f"{name}.ans").write_text(out)
            return tmp / f"{name}.ans", OUT / f"{name}{suffix}.png", "dark", title or command[0]

        jobs = [run("quick-check", ["./quick-check.sh"]),
                run("full-analysis", ["./check-datos-ssd.sh", f"--disk={photos.lower()}"]),
                run("speed-test", ["./check-datos-ssd.sh", f"--disk={photos.lower()}", "--fio", "--yes"]),
                run("history", ["./view-history.sh"])]
        menu = subprocess.run(["./ssd-dashboard.sh"], cwd=ROOT, env=env, input="4\n0\n", capture_output=True, text=True, timeout=30).stdout
        (tmp / "dashboard.ans").write_text(menu[menu.rindex("\x1b[0;36m╭"):].strip("\n"))
        jobs.append((tmp / "dashboard.ans", OUT / f"dashboard{suffix}.png", "dark", "./ssd-dashboard.sh"))
        speed = (tmp / "speed-test.ans").read_text()
        (tmp / "speed-test.ans").write_text(speed[speed.rindex(f"▶ {first}") - 11:speed.rindex(f"▶ {last}") - 11].strip("\n"))
        with ThreadPoolExecutor(5) as pool:
            list(pool.map(lambda j: shoot(*j), jobs))


if __name__ == "__main__":
    main()
