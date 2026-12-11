#!/usr/bin/env python3
"""Génère le site de Brasseur (https://brasseur.0xdba.dev/) dans site/dist/.

    python3 -m pip install -r site/requirements.txt
    python3 site/build.py              # version lue sur la dernière release GitHub
    python3 site/build.py --serve      # puis sert site/dist sur http://localhost:8000

Le texte vit dans site/i18n/<langue>.toml, la mise en page dans site/template.html et
site/style.css, le tableau de comparaison dans site/compare.toml. Les images viennent de
docs/images/ (français) et docs/images/en/ (anglais). Aucune version n'est écrite dans
les sources : elle est lue au moment de la génération (gh, sinon l'API GitHub).
"""

import argparse
import base64
import concurrent.futures
import datetime
import functools
import hashlib
import html
import http.server
import json
import os
import re
import shutil
import subprocess
import sys
import tomllib
import urllib.request
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
OUT = SITE / "dist"
IMAGES = ROOT / "docs" / "images"

DOMAIN = "brasseur.0xdba.dev"
BASE_URL = f"https://{DOMAIN}"
REPO = "dorianbayart/brasseur"
REPO_URL = f"https://github.com/{REPO}"

# Anglais à la racine, français sur /fr/. Les captures anglaises sont dans docs/images/en/.
LANGS = {
    "en": {"path": "/", "images": IMAGES / "en"},
    "fr": {"path": "/fr/", "images": IMAGES},
}

# Largeurs générées pour chaque image (jamais plus que l'original).
WIDTHS = {
    "hero": [800, 1200, 1600, 2400],
    "updates": [640, 1032, 1600, 2064],
    "installed": [640, 1032, 1600, 2064],
    "search": [640, 1032, 1600, 2064],
    "menu": [487, 974],
    "settings": [612, 1224],
}


# --- Version ------------------------------------------------------------------------

def latest_release():
    """Tag, page et zip de la dernière release, avec gh ou l'API GitHub."""
    try:
        out = subprocess.run(
            ["gh", "release", "view", "-R", REPO, "--json", "tagName,url,assets"],
            check=True, capture_output=True, text=True, timeout=30,
        ).stdout
        data = json.loads(out)
        tag, page = data["tagName"], data["url"]
        assets = [a["url"] for a in data["assets"]]
    except (OSError, subprocess.SubprocessError, ValueError, KeyError):
        req = urllib.request.Request(
            f"https://api.github.com/repos/{REPO}/releases/latest",
            headers={"Accept": "application/vnd.github+json", "User-Agent": "brasseur-site-build"},
        )
        token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
        if token:
            req.add_header("Authorization", f"Bearer {token}")
        with urllib.request.urlopen(req, timeout=30) as resp:
            data = json.load(resp)
        tag, page = data["tag_name"], data["html_url"]
        assets = [a["browser_download_url"] for a in data["assets"]]
    zips = [a for a in assets if a.endswith(".zip")]
    if not zips:
        sys.exit(f"La release {tag} n'a pas de zip.")
    return {"tag": tag, "version": tag.removeprefix("v"), "url": page, "zip": zips[0]}


# --- Gabarit --------------------------------------------------------------------------
# Un tout petit moteur : {{ a.b }} (échappé), {{ a.b|md }} (échappé + `code`, **gras**,
# [lien](url)), {{ a.b|raw }}, {% for x in a.b %}…{% endfor %}, {% if a.b %}…{% endif %}.

TOKEN = re.compile(r"{%\s*(.+?)\s*%}|{{\s*([\w.]+)(?:\|(\w+))?\s*}}")


def lookup(ctx, path):
    value = ctx
    for part in path.split("."):
        if isinstance(value, dict) and part in value:
            value = value[part]
        else:
            raise KeyError(f"{path} introuvable dans le gabarit")
    return value


def inline_md(text):
    out = html.escape(text, quote=False)
    out = re.sub(r"`([^`]+)`", r"<code>\1</code>", out)
    out = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", out)
    out = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", r'<a href="\2">\1</a>', out)
    return out


COMMANDS = {
    "install": "brew install dorianbayart/tap/brasseur",
    "xattr": "xattr -dr com.apple.quarantine ~/Applications/Brasseur.app",
    "uninstall": "brew uninstall --zap brasseur",
}


def command_html(cmd):
    """Une commande lisible sur mobile : coupure possible après « / », jamais dans une option."""
    words = []
    for word in cmd.split(" "):
        word = re.sub(r"(?<!~)/", "/<wbr>", html.escape(word))  # jamais « ~/ » seul en bout de ligne
        words.append(f'<span class="nw">{word}</span>' if word.startswith("-") else word)
    return " ".join(words)


def french_spacing(value):
    """Espaces insécables du français : la ponctuation haute et les guillemets ne passent
    jamais seuls à la ligne (fine avant ? ! ;, insécable avant : et dans « »)."""
    if isinstance(value, dict):
        return {k: french_spacing(v) for k, v in value.items()}
    if isinstance(value, list):
        return [french_spacing(v) for v in value]
    if not isinstance(value, str):
        return value
    value = re.sub(r" ([?!;])", "\u202f\\1", value)
    value = re.sub(r" ([:»])", "\u00a0\\1", value)
    return value.replace("« ", "«\u00a0")


def plain(text):
    """Le texte d'un champ |md sans sa mise en forme, pour le JSON-LD et les meta."""
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    return text.replace("`", "").replace("**", "")


def parse(src):
    root, stack, pos = [], [], 0
    node = root
    for m in TOKEN.finditer(src):
        if m.start() > pos:
            node.append(("text", src[pos:m.start()]))
        pos = m.end()
        if m.group(2):
            node.append(("var", m.group(2), m.group(3)))
            continue
        tag = m.group(1).split()
        if tag[0] in ("for", "if"):
            block = (tag[0], tag[1:], [])
            node.append(block)
            stack.append(node)
            node = block[2]
        elif tag[0] in ("endfor", "endif"):
            node = stack.pop()
        else:
            raise SyntaxError(f"Balise inconnue : {m.group(0)}")
    if stack:
        raise SyntaxError("Bloc non fermé dans le gabarit")
    if pos < len(src):
        node.append(("text", src[pos:]))
    return root


def render(nodes, ctx):
    out = []
    for n in nodes:
        if n[0] == "text":
            out.append(n[1])
        elif n[0] == "var":
            value, flt = lookup(ctx, n[1]), n[2]
            if flt == "raw":
                out.append(str(value))
            elif flt == "md":
                out.append(inline_md(str(value)))
            elif flt is None:
                out.append(html.escape(str(value)))
            else:
                raise SyntaxError(f"Filtre inconnu : {flt}")
        elif n[0] == "for":
            name, _, path = n[1]
            for item in lookup(ctx, path):
                out.append(render(n[2], {**ctx, name: item}))
        elif n[0] == "if":
            if lookup(ctx, n[1][0]):
                out.append(render(n[2], ctx))
    return "".join(out)


# --- Images ---------------------------------------------------------------------------

def save_variants(img, stem, widths, sub):
    """Écrit stem-<w>.avif et .webp pour chaque largeur ; renvoie les chemins publics."""
    (OUT / sub).mkdir(parents=True, exist_ok=True)
    made = []
    for w in sorted({min(w, img.width) for w in widths}):
        h = round(img.height * w / img.width)
        resized = img if w == img.width else img.resize((w, h), Image.LANCZOS)
        base = f"{sub}/{stem}-{w}"
        resized.save(OUT / f"{base}.avif", quality=60, speed=6)
        resized.save(OUT / f"{base}.webp", quality=82, method=6)
        made.append((w, f"/{base}"))
    return made


def picture(variants, size, alt, sizes, eager=False, cls=""):
    srcset = lambda ext: ", ".join(f"{p}.{ext} {w}w" for w, p in variants)
    fallback = variants[-1][1] + ".webp"
    loading = 'fetchpriority="high"' if eager else 'loading="lazy" decoding="async"'
    cls_attr = f' class="{cls}"' if cls else ""
    return (
        f'<picture><source type="image/avif" srcset="{srcset("avif")}" sizes="{sizes}">'
        f'<img{cls_attr} src="{fallback}" srcset="{srcset("webp")}" sizes="{sizes}" '
        f'width="{size[0]}" height="{size[1]}" alt="{html.escape(alt)}" {loading}></picture>'
    )


SIZES = {
    "hero": "(min-width: 1120px) 1040px, 94vw",
    "updates": "(min-width: 1120px) 1040px, 94vw",
    "installed": "(min-width: 1120px) 1040px, 94vw",
    "search": "(min-width: 1120px) 1040px, 94vw",
    "menu": "(min-width: 860px) 487px, 94vw",
    "settings": "(min-width: 860px) 420px, 94vw",
}


def build_image(lang, folder, texts, name):
    img = Image.open(folder / (f"{name}.jpg" if name == "hero" else f"{name}.png"))
    img.load()
    if img.mode not in ("RGB", "RGBA"):
        img = img.convert("RGBA")
    variants = save_variants(img, name, WIDTHS[name], f"img/{lang}")
    if name == "hero":
        make_og(img, lang)
    # Les captures sont en @2x : la taille affichée est la moitié des pixels.
    size = (img.width // 2, img.height // 2)
    return picture(variants, size, texts["alt"][name], SIZES[name], eager=(name == "hero"),
                   cls="hero-img" if name == "hero" else "")


def build_images(lang, folder, texts):
    # L'encodage AVIF est lent : une image par cœur.
    with concurrent.futures.ThreadPoolExecutor() as pool:
        jobs = {name: pool.submit(build_image, lang, folder, texts, name) for name in WIDTHS}
        return {name: job.result() for name, job in jobs.items()}


def make_og(hero, lang):
    """Image de partage 1200×630 tirée du hero (16:9, recadré au centre)."""
    w, h = 1200, round(hero.height * 1200 / hero.width)
    og = hero.convert("RGB").resize((w, h), Image.LANCZOS)
    top = (h - 630) // 2
    og.crop((0, top, 1200, top + 630)).save(OUT / f"img/og-{lang}.jpg", quality=86,
                                             optimize=True, progressive=True)


def build_icons():
    icon = Image.open(IMAGES / "icon.png").convert("RGBA")
    tight = icon.crop(icon.getchannel("A").getbbox())
    tight.resize((32, 32), Image.LANCZOS).save(
        OUT / "favicon.ico", sizes=[(16, 16), (32, 32), (48, 48)])
    tight.resize((192, 192), Image.LANCZOS).save(OUT / "icon-192.png", optimize=True)
    # L'icône de l'en-tête : affichée en 40 px, @1x et @2x.
    for s in (40, 80):
        tight.resize((s, s), Image.LANCZOS).save(OUT / f"img/icon-{s}.webp", quality=90)
    # apple-touch-icon : carré plein (iOS arrondit lui-même) ; les coins transparents
    # sont remplis avec le dégradé de l'icône.
    top, bottom = tight.getpixel((tight.width // 2, 4)), tight.getpixel((tight.width // 2, tight.height - 5))
    bg = Image.new("RGBA", tight.size)
    for y in range(tight.height):
        t = y / (tight.height - 1)
        color = tuple(round(a + (b - a) * t) for a, b in zip(top[:3], bottom[:3])) + (255,)
        bg.paste(color, (0, y, tight.width, y + 1))
    bg.alpha_composite(tight)
    bg.convert("RGB").resize((180, 180), Image.LANCZOS).save(OUT / "apple-touch-icon.png", optimize=True)


# --- Pages ----------------------------------------------------------------------------

def csp_hash(code):
    return "'sha256-" + base64.b64encode(hashlib.sha256(code.encode()).digest()).decode() + "'"


def jsonld(obj):
    # « </ » ne doit pas pouvoir fermer le <script>.
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")


def comparison(lang, t, data):
    rows = []
    for row in data["rows"]:
        cells = []
        for value in row["cells"]:
            if isinstance(value, str):
                value = {"v": value}
            kind = value.get("v", "text")
            cells.append({"kind": kind, "text": value.get(lang, ""),
                          "label": t["compare"]["values"][kind] if kind != "text" else ""})
        rows.append({"label": t["compare"]["rows"][row["id"]], "cells": cells})
    return {"tools": data["tools"], "rows": rows}


def build_page(lang, texts, ctx_common, template, compare_data):
    t = texts[lang]
    info = LANGS[lang]
    url = BASE_URL + info["path"]
    pics = build_images(lang, info["images"], t)
    faq = t["faq"]["items"]
    other = next(l for l in LANGS if l != lang)

    rel = ctx_common["release"]
    app = {
        "@context": "https://schema.org",
        "@type": "SoftwareApplication",
        "name": "Brasseur",
        "description": t["meta"]["description"],
        "url": url,
        "inLanguage": lang,
        "applicationCategory": "DeveloperApplication",
        "applicationSubCategory": t["meta"]["subcategory"],
        "operatingSystem": "macOS 15 or later (Apple silicon)",
        "softwareRequirements": "Homebrew",
        "softwareVersion": rel["version"],
        "downloadUrl": rel["zip"],
        "installUrl": url + "#install",
        "releaseNotes": rel["url"],
        "license": "https://www.gnu.org/licenses/agpl-3.0.html",
        "isAccessibleForFree": True,
        "offers": {"@type": "Offer", "price": "0", "priceCurrency": "EUR"},
        "image": f"{BASE_URL}/img/og-{lang}.jpg",
        "screenshot": [f"{BASE_URL}/img/{lang}/{n}-1032.webp" for n in ("updates", "installed", "search")],
        "author": {"@type": "Person", "name": "Dorian Bayart", "url": "https://github.com/dorianbayart"},
        "sameAs": [REPO_URL],
    }
    faq_ld = {
        "@context": "https://schema.org",
        "@type": "FAQPage",
        "inLanguage": lang,
        "mainEntity": [
            {"@type": "Question", "name": plain(i["q"]),
             "acceptedAnswer": {"@type": "Answer", "text": " ".join(plain(p) for p in i["a"])}}
            for i in faq
        ],
    }

    ctx = {
        **ctx_common,
        "t": t,
        "lang": lang,
        "url": url,
        "og_image": f"{BASE_URL}/img/og-{lang}.jpg",
        "alternates": [{"lang": l, "url": BASE_URL + LANGS[l]["path"]} for l in LANGS],
        "other": {"lang": other, "path": LANGS[other]["path"], "label": texts[other]["language_name"]},
        "pic": pics,
        "compare": comparison(lang, t, compare_data),
        "jsonld_app": jsonld(app),
        "jsonld_faq": jsonld(faq_ld),
    }
    page = render(template, ctx)
    dest = OUT / info["path"].strip("/") / "index.html"
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(page)


def build_404(ctx_common, texts):
    links = " · ".join(f'<a href="{LANGS[l]["path"]}" hreflang="{l}">{html.escape(texts[l]["not_found"]["link"])}</a>'
                       for l in LANGS)
    style = ctx_common["style"]
    page = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src {csp_hash(style)}; img-src 'self'">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>{html.escape(texts["en"]["not_found"]["title"])} – Brasseur</title>
<link rel="icon" href="/favicon.ico" sizes="32x32">
<style>{style}</style>
</head>
<body>
<main class="wrap not-found">
<h1>{html.escape(texts["en"]["not_found"]["title"])}</h1>
<p lang="fr">{html.escape(texts["fr"]["not_found"]["title"])}</p>
<p>{links}</p>
</main>
</body>
</html>
"""
    (OUT / "404.html").write_text(page)


def last_change():
    try:
        out = subprocess.run(["git", "log", "-1", "--format=%cs", "--", "site", "docs/images"],
                             cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
        if out:
            return out
    except (OSError, subprocess.SubprocessError):
        pass
    return datetime.date.today().isoformat()


def build_sitemap():
    lastmod = last_change()
    alts = "".join(f'\n    <xhtml:link rel="alternate" hreflang="{l}" href="{BASE_URL}{LANGS[l]["path"]}"/>'
                   for l in LANGS)
    alts += f'\n    <xhtml:link rel="alternate" hreflang="x-default" href="{BASE_URL}/"/>'
    urls = "".join(f"""
  <url>
    <loc>{BASE_URL}{LANGS[l]["path"]}</loc>
    <lastmod>{lastmod}</lastmod>{alts}
  </url>""" for l in LANGS)
    (OUT / "sitemap.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" '
        f'xmlns:xhtml="http://www.w3.org/1999/xhtml">{urls}\n</urlset>\n')
    (OUT / "robots.txt").write_text(f"User-agent: *\nAllow: /\n\nSitemap: {BASE_URL}/sitemap.xml\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--serve", action="store_true", help="servir site/dist sur http://localhost:8000")
    args = parser.parse_args()

    release = latest_release()
    print(f"Dernière release : {release['tag']}")

    if OUT.exists():
        shutil.rmtree(OUT)
    (OUT / "img").mkdir(parents=True)

    style = (SITE / "style.css").read_text().strip()
    script = (SITE / "copy.js").read_text().strip()
    csp = ("default-src 'none'; img-src 'self'; connect-src 'self'; "
           f"style-src {csp_hash(style)}; script-src {csp_hash(script)}; "
           "base-uri 'none'; form-action 'none'")
    ctx_common = {
        "release": release,
        "repo_url": REPO_URL,
        "base_url": BASE_URL,
        "style": style,
        "script": script,
        "csp": csp,
        "year": datetime.date.today().year,
        "cmd": {k: {"text": v, "html": command_html(v)} for k, v in COMMANDS.items()},
    }
    template = parse((SITE / "template.html").read_text())
    compare_data = tomllib.loads((SITE / "compare.toml").read_text())
    texts = {l: tomllib.loads((SITE / "i18n" / f"{l}.toml").read_text()) for l in LANGS}
    texts["fr"] = french_spacing(texts["fr"])
    for row in compare_data["rows"]:
        for cell in row["cells"]:
            if isinstance(cell, dict) and "fr" in cell:
                cell["fr"] = french_spacing(cell["fr"])

    build_icons()
    for lang in LANGS:
        build_page(lang, texts, ctx_common, template, compare_data)
    build_404(ctx_common, texts)
    build_sitemap()
    (OUT / "CNAME").write_text(DOMAIN + "\n")

    total = sum(f.stat().st_size for f in OUT.rglob("*") if f.is_file())
    print(f"Site généré dans {OUT.relative_to(ROOT)}/ ({total // 1024} Kio)")

    if args.serve:
        handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=OUT)
        print("http://localhost:8000/")
        http.server.ThreadingHTTPServer(("127.0.0.1", 8000), handler).serve_forever()


if __name__ == "__main__":
    main()
