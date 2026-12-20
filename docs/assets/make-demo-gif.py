#!/usr/bin/env python3
"""Render the demo GIF and PNG used in the Show Your Plugins post.

Usage:
    python docs/assets/make-demo-gif.py [--out-dir docs/assets] [--frames-dir DIR]

Requires Pillow (PIL). Outputs:
    powershell-skills-demo.gif  (4 frames: failed path -> skill card -> fixed path -> install command)
    powershell-skills-demo.png  (static screenshot of the successful frame)

The error text is the real Windows PowerShell 5.1 output for
'Get-Content C:\Projects\example path\file.txt'; the success output is the real
output for the -LiteralPath form. No network access, no telemetry.
"""
from __future__ import annotations

import argparse
import os
import sys

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError as exc:  # pragma: no cover - environment hint
    sys.exit("Pillow is required: pip install pillow (%s)" % exc)

W, H = 1200, 675

BG = (11, 18, 32)
CARD = (15, 23, 42)
CARD_BORDER = (36, 50, 82)
TERM_BG = (13, 17, 23)
TERM_HEAD = (22, 27, 34)
TERM_BORDER = (40, 52, 74)
TEXT = (230, 237, 243)
MUTED = (148, 163, 184)
DIM = (100, 112, 130)
ACCENT = (125, 211, 252)
GREEN = (63, 185, 80)
GREEN_DIM = (18, 46, 29)
GREEN_BORDER = (46, 120, 62)
RED = (248, 81, 73)
RED_DIM = (58, 22, 26)
RED_BORDER = (140, 52, 52)

FONT_DIRS = [os.environ.get("WINDIR", r"C:\Windows") + r"\Fonts", "/usr/share/fonts", "/Library/Fonts"]


def _font_files(names):
    out = []
    for d in FONT_DIRS:
        for n in names:
            p = os.path.join(d, n)
            if os.path.exists(p):
                out.append(p)
    return out


UI = _font_files(["segoeui.ttf", "DejaVuSans.ttf", "Arial.ttf"])
UI_BOLD = _font_files(["seguisb.ttf", "segoeuib.ttf", "DejaVuSans-Bold.ttf", "Arial Bold.ttf", "Arial.ttf"])
MONO = _font_files(["consola.ttf", "CascadiaMono.ttf", "DejaVuSansMono.ttf", "Courier New.ttf"])
MONO_BOLD = _font_files(["consolab.ttf", "CascadiaMono-Bold.ttf", "DejaVuSansMono-Bold.ttf", "Courier New Bold.ttf"])


def font(paths, size):
    for p in paths:
        try:
            return ImageFont.truetype(p, size)
        except OSError:
            continue
    return ImageFont.load_default()


def fit(draw, text, paths, size, max_width, min_size=12):
    while size > min_size:
        f = font(paths, size)
        if draw.textlength(text, font=f) <= max_width:
            return f
        size -= 1
    return font(paths, min_size)


def pill(draw, x, y, text, fnt, fg, bg, border, pad_x=16, pad_y=8, right=False):
    l, t, r, b = draw.textbbox((0, 0), text, font=fnt)
    tw, th = r - l, b - t
    w = tw + 2 * pad_x
    h = th + 2 * pad_y
    if right:
        x = x - w
    draw.rounded_rectangle([x, y, x + w, y + h], radius=h // 2, fill=bg, outline=border, width=1)
    draw.text((x + pad_x - l, y + pad_y - t), text, font=fnt, fill=fg)
    return w, h


def header(img, draw):
    draw.rectangle([0, 0, W, 5], fill=(56, 120, 190))
    brand = font(MONO_BOLD, 26)
    draw.text((64, 38), "powershell-skills", font=brand, fill=ACCENT)
    bw = draw.textlength("powershell-skills", font=brand)
    draw.text((64 + bw + 18, 46), "PowerShell skills & guardrails for AI agents on Windows", font=font(UI, 17), fill=MUTED)
    pill(draw, W - 64, 40, "DSH plugin  ·  npm 0.7.2", font(UI_BOLD, 16), ACCENT, (17, 34, 58), (39, 78, 122), right=True)
    draw.text((64, H - 30), "github.com/agent-shells/powershell-skills", font=font(UI, 14), fill=DIM)


def status_bar(draw, kind, label, message):
    y = 566
    if kind == "fail":
        fg, bg, border = RED, RED_DIM, RED_BORDER
    elif kind == "pass":
        fg, bg, border = GREEN, GREEN_DIM, GREEN_BORDER
    else:
        fg, bg, border = ACCENT, (17, 34, 58), (39, 78, 122)
    w, _ = pill(draw, 64, y, label, font(UI_BOLD, 17), fg, bg, border)
    draw.text((64 + w + 18, y + 9), message, font=font(UI, 20), fill=TEXT)


def terminal(draw, title, lines):
    x, y, w, h = 64, 112, W - 128, 420
    draw.rounded_rectangle([x, y, x + w, y + h], radius=14, fill=TERM_BG, outline=TERM_BORDER, width=1)
    draw.rectangle([x + 1, y + 1, x + w - 1, y + 44], fill=TERM_HEAD)
    draw.line([x + 1, y + 44, x + w - 1, y + 44], fill=TERM_BORDER, width=1)
    for i, color in enumerate([(248, 81, 73), (210, 153, 34), (63, 185, 80)]):
        cx = x + 26 + i * 22
        draw.ellipse([cx - 6, y + 16, cx + 6, y + 28], fill=color)
    draw.text((x + 104, y + 13), title, font=font(UI, 17), fill=MUTED)

    tx = x + 30
    ty = y + 72
    for segs, size, line_gap in lines:
        cx = tx
        for text, color in segs:
            f = font(MONO, size)
            draw.text((cx, ty), text, font=f, fill=color)
            cx += draw.textlength(text, font=f)
        ty += line_gap


def frame_failed():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    header(img, d)
    terminal(d, "Windows PowerShell 5.1  —  C:\Projects", [
        ([("PS C:\\Projects> ", ACCENT), ("Get-Content C:\\Projects\\example path\\file.txt", TEXT)], 22, 44),
        ([("Get-Content : A positional parameter cannot be found that accepts", RED)], 22, 34),
        ([("argument 'path\\file.txt'.", RED)], 22, 34),
        ([("[ParameterBindingException] CategoryInfo: InvalidArgument: (:) [Get-Content]", DIM)], 15, 30),
    ])
    status_bar(d, "fail", "FAILED", "Path with a space was split into two arguments — the file was never opened.")
    return img


def frame_skill():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    header(img, d)
    x, y, w, h = 64, 112, W - 128, 420
    d.rounded_rectangle([x, y, x + w, y + h], radius=14, fill=CARD, outline=CARD_BORDER, width=1)
    pill(d, x + 32, y + 30, "SKILL LOADED", font(UI_BOLD, 16), ACCENT, (17, 34, 58), (39, 78, 122))
    d.text((x + 32, y + 78), "powershell-command-runner", font=font(MONO_BOLD, 32), fill=TEXT)
    d.text((x + 32, y + 124), "mounted from the DSH plugin bundle  @agent-shells/powershell-skills", font=font(UI, 19), fill=MUTED)
    d.line([x + 32, y + 166, x + w - 32, y + 166], fill=CARD_BORDER, width=1)
    bullets = [
        "Quote paths and use -LiteralPath for exact local paths",
        "PowerShell syntax first: Windows PowerShell 5.1 and PowerShell 7",
        "Probe external tools before calling them; bound commands with timeout_seconds",
        "Read-only cmdlets through the allowlisted Invoke-AgentPowerShell.ps1",
    ]
    by = y + 196
    for b in bullets:
        d.ellipse([x + 40, by + 12, x + 50, by + 22], fill=ACCENT)
        d.text((x + 66, by), b, font=fit(d, b, UI, 23, w - 96), fill=TEXT)
        by += 52
    status_bar(d, "info", "NEXT TURN", "The agent changes its command shape instead of retrying the failed one.")
    return img


def frame_fixed():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    header(img, d)
    terminal(d, "Windows PowerShell 5.1  —  C:\Projects", [
        ([("PS C:\\Projects> ", ACCENT), ("Get-Content -LiteralPath 'C:\\Projects\\example path\\file.txt'", TEXT)], 22, 44),
        ([("alpha", TEXT)], 22, 34),
        ([("beta", TEXT)], 22, 34),
        ([("gamma", TEXT)], 22, 34),
    ])
    status_bar(d, "pass", "PASSED", "Exact path, quoted, -LiteralPath — first try, no retry loop.")
    return img


def frame_install():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    header(img, d)
    x, y, w, h = 64, 132, W - 128, 360
    d.rounded_rectangle([x, y, x + w, y + h], radius=14, fill=CARD, outline=CARD_BORDER, width=1)
    pill(d, x + 32, y + 30, "INSTALL FOR DEEPSEEK HARNESS", font(UI_BOLD, 16), ACCENT, (17, 34, 58), (39, 78, 122))
    cmd = "dsh plugin --profile web add @agent-shells/powershell-skills@0.7.2"
    d.text((x + 32, y + 94), cmd, font=fit(d, cmd, MONO_BOLD, 28, w - 64), fill=ACCENT)
    d.text((x + 32, y + 146), "Pinned version: DSH's pnpm profile skips releases younger than 24 hours (see README).", font=font(UI, 18), fill=MUTED)
    d.line([x + 32, y + 188, x + w - 32, y + 188], fill=CARD_BORDER, width=1)
    lines = [
        "github.com/agent-shells/powershell-skills",
        "Windows PowerShell 5.1 + PowerShell 7   ·   Codex / Claude Code / DeepSeek Harness",
        "read-only allowlist   ·   provenance-signed npm package   ·   English + Chinese README (README.zh.md)",
    ]
    ly = y + 212
    for i, line in enumerate(lines):
        d.text((x + 32, ly), line, font=fit(d, line, UI_BOLD if i == 0 else UI, 22 if i == 0 else 19, w - 64), fill=TEXT if i == 0 else MUTED)
        ly += 42
    status_bar(d, "info", "WHY", "Fewer failed commands, fewer retry loops, a safer default for read-only PowerShell.")
    return img


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out-dir", default=os.path.dirname(os.path.abspath(__file__)))
    ap.add_argument("--frames-dir", default=None)
    args = ap.parse_args()
    os.makedirs(args.out_dir, exist_ok=True)
    frames = [frame_failed(), frame_skill(), frame_fixed(), frame_install()]
    gif_path = os.path.join(args.out_dir, "powershell-skills-demo.gif")
    png_path = os.path.join(args.out_dir, "powershell-skills-demo.png")
    frames[0].save(gif_path, save_all=True, append_images=frames[1:], duration=[2400, 3200, 3000, 3000], loop=0, optimize=True, disposal=2)
    frames[2].save(png_path, optimize=True)
    if args.frames_dir:
        os.makedirs(args.frames_dir, exist_ok=True)
        for i, im in enumerate(frames):
            im.save(os.path.join(args.frames_dir, "frame%d.png" % (i + 1)), optimize=True)
    print("wrote %s (%d bytes)" % (gif_path, os.path.getsize(gif_path)))
    print("wrote %s (%d bytes)" % (png_path, os.path.getsize(png_path)))


if __name__ == "__main__":
    main()
