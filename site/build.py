#!/usr/bin/env python3
"""Génère le site de Brasseur (https://brasseur.0xdba.dev/) dans site/dist/.

    python3 -m pip install -r site/requirements.txt
    python3 site/build.py              # version lue sur la dernière release GitHub
    python3 site/build.py --serve      # puis sert site/dist sur http://localhost:8000

Le texte vit dans site/i18n/<langue>.toml et les guides dans site/guides/<langue>/*.md,
les nouveautés dans CHANGELOG.md (anglais) et CHANGELOG.fr.md (français), à la racine du dépôt,
la mise en page dans site/templates/*.html et site/style.css, le tableau de comparaison
dans site/compare.toml. Les images viennent de
docs/images/ (français), docs/images/en/ (anglais) et docs/images/badges/ (badges des
annuaires). Aucune version n'est écrite dans les sources : elle est lue au moment de la
génération (gh, sinon l'API GitHub).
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
import unicodedata
import urllib.request
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
OUT = SITE / "dist"
IMAGES = ROOT / "docs" / "images"
VIDEOS = SITE / "videos"  # les vidéos du site, faites par scripts/tournage.sh
TEMPLATES = SITE / "templates"
GUIDES = SITE / "guides"

DOMAIN = "brasseur.0xdba.dev"
BASE_URL = f"https://{DOMAIN}"
REPO = "dorianbayart/brasseur"
REPO_URL = f"https://github.com/{REPO}"

# Anglais à la racine, français sur /fr/. Les captures anglaises sont dans docs/images/en/.
LANGS = {
    "en": {"path": "/", "images": IMAGES / "en"},
    "fr": {"path": "/fr/", "images": IMAGES},
}

# Les pages fixes et leur adresse dans chaque langue. Un guide est servi sous
# <guides>/<slug>/, avec le slug écrit dans son en-tête.
PATHS = {
    "home": {"en": "/", "fr": "/fr/"},
    "compare": {"en": "/compare/", "fr": "/fr/comparatif/"},
    "guides": {"en": "/guides/", "fr": "/fr/guides/"},
    "changelog": {"en": "/whats-new/", "fr": "/fr/nouveautes/"},
}
# Les nouveautés de chaque langue : les mêmes que l'app lit (scripts/build.sh les y copie).
CHANGELOGS = {"en": ROOT / "CHANGELOG.md", "fr": ROOT / "CHANGELOG.fr.md"}

MONTHS = {
    "en": ["January", "February", "March", "April", "May", "June", "July", "August",
           "September", "October", "November", "December"],
    "fr": ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août",
           "septembre", "octobre", "novembre", "décembre"],
}

# Les annuaires qui présentent Brasseur : leurs badges, dans le pied de page de l'accueil.
# Chaque badge a une version claire et une version sombre (<nom>-light, <nom>-dark) dans
# docs/images/badges/, servies par le site : rien n'est chargé depuis l'annuaire.
BADGES = [
    {"name": "macmenubar", "ext": "png", "alt": "Featured on MacMenuBar",
     "url": "https://macmenubar.com/brasseur/", "width": 208, "height": 48},
    {"name": "macapp-directory", "ext": "svg", "alt": "Listed on macapp.directory",
     "url": "https://macapp.directory/apps/brasseur?ref=badge", "width": 208, "height": 54},
]

# Largeurs générées pour chaque image (jamais plus que l'original).
WIDTHS = {
    "hero": [800, 1200, 1600, 2400],
    "updates": [640, 1032, 1600, 2064],
    "installed": [640, 1032, 1600, 2064],
    "search": [640, 1032, 1600, 2064],
    "menu": [487, 974],
    "settings": [640, 1032, 1600, 2064],
    "services": [640, 1032, 1600, 2064],
}
# Les captures des guides, sans ombre : le CSS la dessine, et le bord de la fenêtre s'aligne sur le texte.
GUIDE_WIDTHS = {
    "guide-services": [684, 1368, 1840],
    "guide-adopt": [684, 1368, 1840],
    "guide-settings": [684, 1368, 1840],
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
# [lien](url)), {{ a.b|raw }}, {% for x in a.b %}…{% endfor %}, {% if a.b %}…{% endif %} (clé absente : faux).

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


def nowrap_options(text):
    """Une option comme « --adopt » ne se coupe pas en bout de ligne."""
    return re.sub(r"(?<!\S)--?\w[\w-]*", r'<span class="nw">\g<0></span>', text)


def command_html(cmd):
    """Une commande lisible sur mobile : coupure possible après « / », jamais dans une option."""
    return nowrap_options(re.sub(r"(?<!~)/", "/<wbr>", html.escape(cmd)))  # jamais « ~/ » seul en bout de ligne


def french_spacing(value):
    """Espaces insécables du français : la ponctuation haute et les guillemets ne passent
    jamais seuls à la ligne (fine avant ? ! ;, insécable avant : et dans « »), ni une durée
    coupée en deux (« 3 jours »)."""
    if isinstance(value, dict):
        return {k: french_spacing(v) for k, v in value.items()}
    if isinstance(value, list):
        return [french_spacing(v) for v in value]
    if not isinstance(value, str):
        return value
    # Le code et l'adresse des liens restent tels quels.
    parts = re.split(r"(```.*?```|`[^`\n]*`|\]\([^)]*\))", value, flags=re.S)
    for i in range(0, len(parts), 2):
        part = re.sub(r" ([?!;])", "\u202f\\1", parts[i])
        part = re.sub(r" ([:»])", "\u00a0\\1", part)
        part = re.sub(r"(\d) (h|heures?|jours?)\b", "\\1\u00a0\\2", part)
        parts[i] = part.replace("« ", "«\u00a0")
    return "".join(parts)


def slugify(text):
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def code_block(code, t):
    """Un bloc de commandes des guides, avec son bouton Copier."""
    esc = html.escape(code)
    c = {k: html.escape(v) for k, v in t["copy"].items()}
    return (f'<div class="cmd cmd-block"><pre><code>{esc}</code></pre>'
            f'<button type="button" data-copy="{esc}" data-done="{c["done"]}" data-fail="{c["fail"]}" '
            f'aria-live="polite" hidden>{c["label"]}</button></div>')


def block_md(text, t, image=None):
    """Le Markdown des guides : titres ## et ###, paragraphes, listes « - » et « 1. »,
    blocs de commandes entre ```, captures « ![texte alternatif](nom) » seules sur leur ligne,
    rendues par image(nom, texte) (« clip-nom » pour une vidéo). Une ligne par élément de liste. Renvoie le HTML et le
    sommaire : les titres ##, avec leurs sous-titres ###."""
    out, toc = [], []
    for chunk in re.split(r"(```.*?```)", text, flags=re.S):
        if chunk.startswith("```"):
            out.append(code_block(chunk[3:-3].split("\n", 1)[1].rstrip("\n"), t))
            continue
        for block in re.split(r"\n\s*\n", chunk.strip()):
            lines = block.splitlines()
            heading = re.fullmatch(r"(#{2,3}) (.+)", block)
            shot = re.fullmatch(r"!\[([^\]]+)\]\(([\w-]+)\)", block)
            if not lines:
                continue
            if shot:
                out.append(image(shot.group(2), shot.group(1)))
            elif heading:
                n, title = len(heading.group(1)), heading.group(2)
                label = nowrap_options(inline_md(title))
                entry = {"id": slugify(plain(title)), "label": label, "sub": []}
                (toc if n == 2 else toc[-1]["sub"]).append(entry)
                out.append(f'<h{n} id="{entry["id"]}">{label}</h{n}>')
            elif all(line.startswith("- ") for line in lines):
                out.append("<ul>" + "".join(f"<li>{inline_md(line[2:])}</li>" for line in lines) + "</ul>")
            elif all(re.match(r"\d+\. ", line) for line in lines):
                out.append("<ol>" + "".join(f"<li>{inline_md(line.split(' ', 1)[1])}</li>"
                                            for line in lines) + "</ol>")
            else:
                out.append(f"<p>{inline_md(' '.join(lines))}</p>")
    return "\n".join(out), toc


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
            try:
                shown = lookup(ctx, n[1][0])
            except KeyError:  # une clé absente vaut « faux »
                shown = False
            if shown:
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
    "settings": "(min-width: 1120px) 1040px, 94vw",
    "services": "(min-width: 1120px) 1040px, 94vw",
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


SHOTS = {}  # (langue, nom) -> (variantes, taille affichée) : chaque capture des guides n'est encodée qu'une fois.
GUIDE_COLUMN = 684  # la largeur du texte des guides : 38em de 18px


def guide_image(lang, name, alt):
    """Une capture dans un guide : à sa taille réelle, sans dépasser la colonne du texte. Un clic
    l'ouvre en grand, pour lire les détails d'une fenêtre réduite."""
    if (lang, name) not in SHOTS:
        img = Image.open(LANGS[lang]["images"] / f"{name}.png")
        img.load()
        variants = save_variants(img, name, GUIDE_WIDTHS[name], f"img/{lang}")
        SHOTS[(lang, name)] = (variants, (img.width // 2, img.height // 2))
    variants, size = SHOTS[(lang, name)]
    shown = min(size[0], GUIDE_COLUMN)
    sizes = f"(min-width: 960px) {shown}px, min({shown}px, calc(100vw - 32px))"
    return (f'<figure class="guide-shot"><a href="{variants[-1][1]}.webp">'
            f'{picture(variants, size, alt, sizes)}</a></figure>')


def clip(lang, name, alt, t, guide=False):
    """Une vidéo de scripts/tournage.sh : AV1, sinon H.264, avec son image fixe. Sans son, en boucle ;
    clips.js la lance quand elle est à l'écran. Sans JavaScript, les contrôles du navigateur."""
    src = VIDEOS / lang
    info = json.loads((src / f"{name}.json").read_text())
    dest = OUT / "video" / lang
    dest.mkdir(parents=True, exist_ok=True)
    for codec in ("av1", "h264"):
        shutil.copyfile(src / f"{name}.{codec}.mp4", dest / f"{name}.{codec}.mp4")
    poster = Image.open(src / f"{name}.png")
    poster.save(dest / f"{name}.webp", quality=82, method=6)
    url = f"/video/{lang}/{name}"
    width, height = info["width"] // 2, info["height"] // 2
    if guide:
        width, height = min(width, GUIDE_COLUMN), round(height * min(width, GUIDE_COLUMN) / width)
    icons = ('<svg class="clip-play" viewBox="0 0 16 16" aria-hidden="true"><path d="M4.5 2.8v10.4L13 8z"/></svg>'
             '<svg class="clip-pause" viewBox="0 0 16 16" aria-hidden="true"><path d="M4 3h3v10H4zM9 3h3v10H9z"/></svg>')
    return (f'<div class="clip{" clip-guide" if guide else ""}"><video data-clip controls muted loop playsinline preload="none" '
            f'poster="{url}.webp" width="{width}" height="{height}" aria-label="{html.escape(alt)}">'
            f'<source src="{url}.av1.mp4" type=\'video/mp4; codecs="{info["av1"]}"\'>'
            f'<source src="{url}.h264.mp4" type="video/mp4"></video>'
            f'<button type="button" class="clip-toggle" hidden data-play="{html.escape(t["clip"]["play"])}" '
            f'data-pause="{html.escape(t["clip"]["pause"])}">{icons}</button></div>')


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


def build_badges():
    """Les badges des annuaires : SVG copiés tels quels, PNG convertis en AVIF."""
    dest = OUT / "img" / "badges"
    dest.mkdir(parents=True)
    badges = []
    for b in BADGES:
        urls = {}
        for theme in ("light", "dark"):
            src = IMAGES / "badges" / f"{b['name']}-{theme}.{b['ext']}"
            out = dest / (src.name if b["ext"] == "svg" else f"{src.stem}.avif")
            if b["ext"] == "svg":
                shutil.copyfile(src, out)
            else:
                Image.open(src).save(out, quality=90, subsampling="4:4:4", speed=0)
            urls[theme] = f"/img/badges/{out.name}"
        badges.append({**b, **urls})
    return badges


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


def load_guides():
    """Les guides : site/guides/<langue>/<nom>.md, un en-tête TOML entre deux lignes +++,
    puis le texte. Un même guide porte le même nom de fichier dans chaque langue."""
    guides = {}
    for lang in LANGS:
        for f in sorted((GUIDES / lang).glob("*.md")):
            _, head, body = f.read_text().split("+++\n", 2)
            meta = {**tomllib.loads(head), "body": body.strip()}
            if lang == "fr":
                meta = french_spacing(meta)
            meta["path"] = f"{PATHS['guides'][lang]}{meta['slug']}/"
            guides.setdefault(f.stem, {})[lang] = meta
    for name, by_lang in guides.items():
        if set(by_lang) != set(LANGS):
            sys.exit(f"Le guide {name} n'existe pas dans toutes les langues.")
    return dict(sorted(guides.items(), key=lambda kv: kv[1]["en"]["order"]))


def load_changelog():
    """Les versions de CHANGELOG.md et CHANGELOG.fr.md : « ## 1.6.0 — 2026-12-21 », puis une ligne
    « - texte » par nouveauté. Les deux fichiers doivent avoir les mêmes versions, dans le même ordre."""
    out = {}
    for lang, path in CHANGELOGS.items():
        releases = []
        for line in path.read_text().splitlines():
            head = re.fullmatch(r"## (\S+) — (\d{4}-\d{2}-\d{2})", line.strip())
            if head:
                d = datetime.date.fromisoformat(head.group(2))
                releases.append({"version": head.group(1), "date": d.isoformat(), "day": d,
                                 "date_label": long_date(d, lang), "id": "v" + head.group(1), "lines": []})
            elif line.startswith("## "):
                sys.exit(f"{path.name} : titre de version illisible : {line}")
            elif line.startswith("- ") and releases:
                releases[-1]["lines"].append(line[2:].strip())
        if lang == "fr":
            for r in releases:
                r["lines"] = french_spacing(r["lines"])
        out[lang] = releases
    versions = {lang: [r["version"] for r in rs] for lang, rs in out.items()}
    if len(set(map(tuple, versions.values()))) != 1:
        sys.exit(f"CHANGELOG.md et CHANGELOG.fr.md n'ont pas les mêmes versions : {versions}")
    return out


def long_date(d, lang):
    month = MONTHS[lang][d.month - 1]
    return f"{month} {d.day}, {d.year}" if lang == "en" else f"{d.day} {month} {d.year}"


def breadcrumb_ld(crumbs):
    return {
        "@context": "https://schema.org",
        "@type": "BreadcrumbList",
        "itemListElement": [{"@type": "ListItem", "position": i + 1, "name": c["name"],
                             "item": BASE_URL + c["path"]} for i, c in enumerate(crumbs)],
    }


def article_ld(kind, headline, description, url, lang, published, updated):
    return {
        "@context": "https://schema.org",
        "@type": kind,
        "headline": headline,
        "description": description,
        "url": url,
        "mainEntityOfPage": url,
        "inLanguage": lang,
        "datePublished": published.isoformat(),
        "dateModified": updated.isoformat(),
        "image": f"{BASE_URL}/img/og-{lang}.jpg",
        "author": {"@type": "Person", "name": "Dorian Bayart", "url": "https://github.com/dorianbayart"},
        "about": {"@type": "SoftwareApplication", "name": "Brasseur", "url": BASE_URL + PATHS["home"][lang]},
    }


def app_ld(lang, t, url, release, release_notes):
    return {
        "@context": "https://schema.org",
        "@type": "SoftwareApplication",
        "name": "Brasseur",
        "description": t["meta"]["description"],
        "url": url,
        "inLanguage": lang,
        "applicationCategory": "DeveloperApplication",
        "applicationSubCategory": t["meta"]["subcategory"],
        "operatingSystem": t["meta"]["os"],
        "softwareRequirements": "Homebrew",
        "softwareVersion": release["version"],
        "downloadUrl": release["zip"],
        "installUrl": url + "#install",
        "releaseNotes": release_notes,
        "license": "https://www.gnu.org/licenses/agpl-3.0.html",
        "isAccessibleForFree": True,
        "offers": {"@type": "Offer", "price": "0", "priceCurrency": "EUR"},
        "image": f"{BASE_URL}/img/og-{lang}.jpg",
        "screenshot": [f"{BASE_URL}/img/{lang}/{n}-1032.webp" for n in ("updates", "installed", "search")],
        "author": {"@type": "Person", "name": "Dorian Bayart", "url": "https://github.com/dorianbayart"},
        "sameAs": [REPO_URL],
    }


def write_page(path, text):
    dest = OUT / path.strip("/") / "index.html"
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(text)


def build_pages(texts, guides, compare_data, changelog, ctx_common, tpl):
    """Toutes les pages, dans chaque langue. Renvoie, pour le sitemap, les adresses de
    chaque page dans chaque langue et sa date de dernière modification."""
    release = ctx_common["release"]
    site_date = datetime.date.fromisoformat(last_change())
    sitemap = [
        (PATHS["home"], site_date),
        (PATHS["compare"], texts["en"]["compare_page"]["updated"]),
        (PATHS["guides"], max(g["en"]["updated"] for g in guides.values())),
        (PATHS["changelog"], changelog["en"][0]["day"]),
    ] + [({l: g[l]["path"] for l in LANGS}, g["en"]["updated"]) for g in guides.values()]

    for lang in LANGS:
        t = texts[lang]
        other = next(l for l in LANGS if l != lang)
        links = {k: PATHS[k][lang] for k in PATHS}
        cp, gp, np = t["compare_page"], t["guides_page"], t["changelog_page"]
        guide_list = [{**g[lang], "id": name, "url": g[lang]["path"]} for name, g in guides.items()]
        learn = [{"url": g["url"], "name": g["short"]} for g in guide_list]
        learn.append({"url": links["compare"], "name": cp["short"]})
        base = {
            **ctx_common,
            "t": t,
            "lang": lang,
            "home": links["home"],
            "links": links,
            "footer_guides": learn,
            "og_image": f"{BASE_URL}/img/og-{lang}.jpg",
            "compare": comparison(lang, t, compare_data),
            "cp": cp,
            "gp": gp,
            "np": np,
        }
        base["cta"] = render(tpl["cta"], base)
        home_crumb = {"name": "Brasseur", "path": links["home"]}
        guides_crumb = {"name": gp["short"], "path": links["guides"]}

        def page(paths, body, title, description, *, og_title=None, og_description=None,
                 og_type="article", crumbs=(), lds=(), current=None):
            url = BASE_URL + paths[lang]
            # aria-current : « page » sur la page du menu elle-même, « true » sur un guide, rangé dessous.
            here = "page" if paths in PATHS.values() else "true"
            nav = [
                {"href": links["home"] + "#features", "label": t["nav"]["features"]},
                {"href": links["compare"], "label": t["nav"]["compare"], "current": current == "compare" and here},
                {"href": links["guides"], "label": t["nav"]["guides"], "current": current == "guides" and here},
                {"href": links["home"] + "#faq", "label": t["nav"]["faq"]},
                {"href": links["home"] + "#install", "label": t["nav"]["install"]},
            ]
            lds = list(lds) + ([breadcrumb_ld(crumbs)] if crumbs else [])
            ctx = {
                **base,
                "body": body,
                "nav": nav,
                "other": {"lang": other, "path": paths[other], "label": texts[other]["language_name"]},
                "page": {
                    "title": title,
                    "description": description,
                    "url": url,
                    "og_title": og_title or title,
                    "og_description": og_description or description,
                    "og_type": og_type,
                    "alternates": [{"lang": l, "url": BASE_URL + paths[l]} for l in LANGS],
                    "x_default": BASE_URL + paths["en"],
                    "crumbs": [{"name": c["name"], "url": c["path"] if i < len(crumbs) - 1 else "",
                                "here": i == len(crumbs) - 1} for i, c in enumerate(crumbs)],
                    "jsonld": [jsonld(x) for x in lds],
                    "badges": ctx_common["badges"] if paths is PATHS["home"] else [],
                },
            }
            write_page(paths[lang], render(tpl["layout"], ctx))

        # Accueil
        url = BASE_URL + links["home"]
        faq = []
        for item in t["faq"]["items"]:
            item = dict(item)
            if "guide" in item:
                g = guides[item["guide"]][lang]
                item["more"] = {"url": g["path"], "name": g["h1"]}
                # Une section précise du guide : son titre, et son ancre.
                if "section" in item:
                    title = item["section"]
                    if f"## {title}\n" not in g["body"]:
                        sys.exit(f"Section introuvable dans le guide {item['guide']} ({lang}) : {title}")
                    item["more"] = {"url": f"{g['path']}#{slugify(title)}", "name": title}
            faq.append(item)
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
        website_ld = {"@context": "https://schema.org", "@type": "WebSite", "name": "Brasseur",
                      "url": url, "inLanguage": lang}
        pic = build_images(lang, LANGS[lang]["images"], t)
        # Le menu et la recherche, en mouvement : la mise à jour depuis le menu, puis une installation.
        pic["menu"] = clip(lang, "maj", t["alt"]["clip_maj"], t)
        pic["search"] = clip(lang, "recherche", t["alt"]["clip_recherche"], t)
        body = render(tpl["home"], {**base, "pic": pic, "faq": faq,
                                    "table": render(tpl["table"], base)})
        page(PATHS["home"], body, t["meta"]["title"], t["meta"]["description"],
             og_title=t["meta"]["og_title"], og_description=t["meta"]["og_description"], og_type="website",
             lds=[website_ld, app_ld(lang, t, url, release, BASE_URL + links["changelog"]), faq_ld])

        # Comparatif
        crumbs = [home_crumb, {"name": cp["short"], "path": links["compare"]}]
        body = render(tpl["compare"], {**base, "table": render(tpl["table"], base)})
        page(PATHS["compare"], body, cp["title"], cp["description"], crumbs=crumbs, current="compare",
             lds=[article_ld("Article", cp["h1"], cp["description"], BASE_URL + links["compare"], lang,
                             cp["published"], cp["updated"])])

        # Index des guides
        body = render(tpl["guides"], {**base, "guides": guide_list})
        page(PATHS["guides"], body, gp["title"], gp["description"], crumbs=[home_crumb, guides_crumb],
             current="guides", og_type="website",
             lds=[{"@context": "https://schema.org", "@type": "CollectionPage", "name": gp["h1"],
                   "description": gp["description"], "url": BASE_URL + links["guides"], "inLanguage": lang,
                   "hasPart": [{"@type": "TechArticle", "headline": g["h1"], "url": BASE_URL + g["url"]}
                               for g in guide_list]}])

        # Nouveautés
        body = render(tpl["changelog"], {**base, "releases": changelog[lang]})
        page(PATHS["changelog"], body, np["title"], np["description"], og_type="website",
             crumbs=[home_crumb, {"name": np["short"], "path": links["changelog"]}])

        # Guides
        for g in guide_list:
            text, toc = block_md(g["body"], t, lambda name, alt: clip(lang, name[5:], alt, t, guide=True)
                                 if name.startswith("clip-") else guide_image(lang, name, alt))
            view = {**g, "html": text, "updated_label": long_date(g["updated"], lang)}
            related = [{"url": r["url"], "name": r["h1"]} for r in guide_list if r["id"] != g["id"]]
            related.append({"url": links["compare"], "name": cp["h1"]})
            body = render(tpl["guide"], {**base, "g": view, "related": related,
                                         "toc": render(tpl["toc"], {"toc": toc})})
            paths = {l: guides[g["id"]][l]["path"] for l in LANGS}
            page(paths, body, g["title"], g["description"],
                 crumbs=[home_crumb, guides_crumb, {"name": g["short"], "path": g["url"]}], current="guides",
                 lds=[article_ld("TechArticle", g["h1"], g["description"], BASE_URL + g["url"], lang,
                                 g["published"], g["updated"])])
    return sitemap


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


def build_sitemap(pages):
    urls = []
    for paths, lastmod in pages:
        alts = "".join(f'\n    <xhtml:link rel="alternate" hreflang="{l}" href="{BASE_URL}{paths[l]}"/>'
                       for l in LANGS)
        alts += f'\n    <xhtml:link rel="alternate" hreflang="x-default" href="{BASE_URL}{paths["en"]}"/>'
        urls += [f"""
  <url>
    <loc>{BASE_URL}{paths[l]}</loc>
    <lastmod>{lastmod.isoformat()}</lastmod>{alts}
  </url>""" for l in LANGS]
    (OUT / "sitemap.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" '
        f'xmlns:xhtml="http://www.w3.org/1999/xhtml">{"".join(urls)}\n</urlset>\n')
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
    script = "\n".join((SITE / f).read_text().strip() for f in ("copy.js", "clips.js"))
    csp = ("default-src 'none'; img-src 'self'; media-src 'self'; connect-src 'self'; "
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
    tpl = {f.stem: parse(f.read_text()) for f in TEMPLATES.glob("*.html")}
    compare_data = tomllib.loads((SITE / "compare.toml").read_text())
    texts = {l: tomllib.loads((SITE / "i18n" / f"{l}.toml").read_text()) for l in LANGS}
    texts["fr"] = french_spacing(texts["fr"])
    for row in compare_data["rows"]:
        for cell in row["cells"]:
            if isinstance(cell, dict) and "fr" in cell:
                cell["fr"] = french_spacing(cell["fr"])
    guides = load_guides()
    changelog = load_changelog()

    build_icons()
    ctx_common["badges"] = build_badges()
    pages = build_pages(texts, guides, compare_data, changelog, ctx_common, tpl)
    build_404(ctx_common, texts)
    build_sitemap(pages)
    (OUT / "CNAME").write_text(DOMAIN + "\n")

    total = sum(f.stat().st_size for f in OUT.rglob("*") if f.is_file())
    print(f"Site généré dans {OUT.relative_to(ROOT)}/ ({total // 1024} Kio)")

    if args.serve:
        handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=OUT)
        print("http://localhost:8000/")
        http.server.ThreadingHTTPServer(("127.0.0.1", 8000), handler).serve_forever()


if __name__ == "__main__":
    main()
