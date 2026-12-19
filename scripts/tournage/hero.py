#!/usr/bin/env python3
"""Le hero du README et du site (1600×900 @2x) : une page HTML rendue par Chrome headless.

    python3 scripts/tournage/hero.py <fr|en> <fenetre.png> <menu.png> <sortie.jpg>

Les deux captures viennent de scripts/tournage.sh (scène hero), avec leur ombre.
"""
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

TEXTES = {
    "fr": {
        "titre": "Homebrew<br>en pilote<br>automatique.",
        "taille": 80,
        "sous_titre": "Tout ce que vous avez installé avec Homebrew se met à jour tout seul, en arrière&#8209;plan.",
        "jamais": "Plus jamais.",
        "pied": "Libre et gratuit · macOS&nbsp;15+",
    },
    "en": {
        "titre": "Homebrew<br>on autopilot.",
        "taille": 89,
        "sous_titre": "Every app and tool you installed with Homebrew updates itself, in the background.",
        "jamais": "Never again.",
        "pied": "Free &amp; open source · macOS&nbsp;15+",
    },
}

PAGE = """<!DOCTYPE html>
<html lang="{lang}"><head><meta charset="utf-8"><style>
html,body{{margin:0;width:1600px;height:900px;overflow:hidden}}
body{{position:relative;font-family:-apple-system,"SF Pro Display",system-ui,sans-serif;color:#2b1806;
background:radial-gradient(120% 120% at 8% 0%,#ffd86e 0%,#f8b545 38%,#ee9433 70%,#e17a22 100%)}}
.brand{{position:absolute;left:100px;top:112px;display:flex;align-items:center;gap:26px}}
.brand img{{width:62px;height:62px;filter:drop-shadow(0 6px 10px rgba(120,60,0,.28))}}
.brand span{{font-size:34px;font-weight:800;letter-spacing:-.02em}}
h1{{position:absolute;left:92px;top:205px;margin:0;font-size:{taille}px;line-height:.98;font-weight:900;letter-spacing:-.055em;color:#2b1806}}
.sub{{position:absolute;left:92px;width:540px;font-size:31px;line-height:1.36;font-weight:500;letter-spacing:-.01em;color:#4a2a0c}}
.cmd{{position:absolute;left:92px;display:flex;align-items:center;gap:22px}}
.pill{{position:relative;background:#1e1a17;color:#f1ece6;border-radius:16px;padding:12px 20px;font:500 23px/1.2 "SF Mono",Menlo,monospace;box-shadow:0 10px 24px rgba(90,40,0,.25)}}
.pill .d{{color:#8d867f}}
.pill:after{{content:"";position:absolute;left:14px;right:14px;top:50%;height:4px;background:#f04a3a;border-radius:2px;transform:rotate(-2deg)}}
.never{{font-size:30px;font-weight:800;letter-spacing:-.02em}}
.foot{{position:absolute;left:92px;bottom:70px;font-size:22px;font-weight:600;color:#6b3c10}}
.win{{position:absolute;left:668px;top:118px;width:960px}}
.menu{{position:absolute;left:1045px;top:{menu_top}px;width:420px}}
</style></head><body>
<div class="brand"><img src="{icone}"><span>Brasseur</span></div>
<h1 id="h">{titre}</h1>
<p class="sub" id="s">{sous_titre}</p>
<div class="cmd" id="c"><div class="pill"><span class="d">$</span> brew upgrade --greedy</div><div class="never">{jamais}</div></div>
<div class="foot">{pied}</div>
<img class="win" src="{fenetre}"><img class="menu" src="{menu}">
<script>
const h=document.getElementById('h').getBoundingClientRect();
const s=document.getElementById('s'); s.style.top=(h.bottom+34)+'px';
const c=document.getElementById('c'); c.style.top=(s.getBoundingClientRect().bottom+40)+'px';
</script></body></html>
"""


def main():
    if len(sys.argv) != 5 or sys.argv[1] not in TEXTES:
        sys.exit(__doc__.strip().splitlines()[2].strip())
    lang, fenetre, menu, sortie = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4])
    t = TEXTES[lang]
    # Le menu, à 420 points de large, part de 462 ; s'il est plus haut, il remonte pour finir
    # un peu avant le bas de l'image (son ombre peut déborder).
    with Image.open(menu) as m:
        hauteur = round(m.height * 420 / m.width)
    menu_top = min(462, 900 - hauteur + 12)
    page = PAGE.format(lang=lang, taille=t["taille"], titre=t["titre"], sous_titre=t["sous_titre"],
                       jamais=t["jamais"], pied=t["pied"], menu_top=menu_top,
                       icone=(ROOT / "docs/images/icon.png").as_uri(),
                       fenetre=fenetre.resolve().as_uri(), menu=menu.resolve().as_uri())
    with tempfile.TemporaryDirectory() as tmp:
        source, png = Path(tmp) / "hero.html", Path(tmp) / "hero.png"
        source.write_text(page)
        subprocess.run([CHROME, "--headless=new", "--hide-scrollbars", "--window-size=1600,900",
                        "--force-device-scale-factor=2", "--allow-file-access-from-files", "--virtual-time-budget=2000",
                        f"--screenshot={png}", source.as_uri()],
                       check=True, capture_output=True)
        Image.open(png).convert("RGB").save(sortie, quality=88, optimize=True, progressive=True)
    print(f"  {sortie} (menu à {menu_top})")


if __name__ == "__main__":
    main()
