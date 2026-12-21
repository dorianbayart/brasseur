#!/bin/bash
# Refait les captures du README et du site (docs/images) et les vidéos du site (site/videos), en français et en anglais.
#
#   scripts/tournage.sh                 tout
#   scripts/tournage.sh captures        les captures seulement
#   scripts/tournage.sh videos          les vidéos seulement
#   scripts/tournage.sh menu maj …      certaines scènes (liste plus bas, fonctions scene_*)
#   LANGUES=fr scripts/tournage.sh …    une seule langue
#
# Une copie de Brasseur construite avec -DTOURNAGE (voir Sources/Brasseur/Tournage.swift), identifiant
# dev.0xdba.BrasseurTournage, montre les vrais paquets et services du Mac avec des mises à jour fixées,
# et simule toute commande brew qui changerait quelque chose : rien ne bouge sur le Mac.
#
# Prérequis : ffmpeg avec libsvtav1 et libx264 (brew install ffmpeg), Google Chrome (hero), l'autorisation
# « Enregistrement de l'écran » pour le terminal, un écran Retina, macOS en mode sombre.
# Pendant les vidéos, ne pas toucher au Mac : un clic ou une touche fermerait le menu filmé.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
WORK=$ROOT/build/tournage
APP=$WORK/Brasseur.app
BIN=$APP/Contents/MacOS/Brasseur
PILOTE=$WORK/pilote
# Ordres à la copie de tournage (voir Tournage.swift) : elle lit ce fichier, même pendant qu'un menu est ouvert.
ORDRES=$WORK/ordres
ID=dev.0xdba.BrasseurTournage
LANGUES=${LANGUES:-fr en}
PID=""

# Touches (codes de macOS).
HAUT=126; BAS=125; DROITE=124; ENTREE=36

construire() {
    echo "Construction de la copie de tournage…"
    [ -f build/AppIcon.icns ] || scripts/build.sh >/dev/null
    if ! swift build -c release -Xswiftc -DTOURNAGE --build-path "$WORK/swift" >"$WORK/swift.log" 2>&1; then
        grep -E "error" "$WORK/swift.log" || tail -20 "$WORK/swift.log"
        exit 1
    fi
    rm -rf "$APP"
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    cp "$(swift build -c release --build-path "$WORK/swift" --show-bin-path)/Brasseur" "$BIN"
    cp Resources/Info.plist "$APP/Contents/Info.plist"
    cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    cp CHANGELOG.md CHANGELOG.fr.md "$APP/Contents/Resources/"
    for lang in en fr; do mkdir -p "$APP/Contents/Resources/$lang.lproj" && : > "$APP/Contents/Resources/$lang.lproj/InfoPlist.strings"; done
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" "$APP/Contents/Info.plist"
    codesign --force --sign - "$APP" 2>/dev/null
    swiftc -O -parse-as-library scripts/tournage/pilote.swift -o "$PILOTE"
    # Réglages propres à la copie : partis de zéro à chaque tournage.
    defaults delete $ID >/dev/null 2>&1 || true
    defaults write $ID notifyNewUpdates -bool true
    defaults write $ID downloadSiteIcons -bool true
    defaults write $ID autoUpgrade -bool true
}

nettoyer() {
    arreter
    defaults delete $ID >/dev/null 2>&1 || true
    rm -f "$HOME/Library/Preferences/$ID.plist"
}
trap nettoyer EXIT

# lancer <langue> [VAR=valeur…] : lance la copie, attend qu'elle soit prête, lit BARRE et FENETRE.
lancer() {
    local lang=$1; shift
    arreter
    rm -f "$ORDRES"
    env ORDRES="$ORDRES" "$@" "$BIN" -AppleLanguages "($lang)" -AppleShowScrollBars WhenScrolling >"$WORK/app.log" 2>&1 &
    PID=$!
    for _ in $(seq 90); do grep -q '^PRET' "$WORK/app.log" && break; sleep 1; done
    grep -q '^PRET' "$WORK/app.log" || { echo "La copie de tournage ne répond pas :"; tail -5 "$WORK/app.log"; exit 1; }
    BARRE=$(awk '/^BARRE/ {print $2","$3","$4","$5}' "$WORK/app.log" | tail -1)
    FENETRE=$(awk '/^FENETRE/ {print $2}' "$WORK/app.log" | tail -1)
}

arreter() {
    if [ -n "$PID" ]; then
        kill "$PID" 2>/dev/null || true
        sleep 1
        kill -9 "$PID" 2>/dev/null || true
        PID=""
    fi
}

ordre() { echo "$1" >> "$ORDRES"; }
touches() { "$PILOTE" touches "$PID" "$@"; }
vers() { "$PILOTE" vers "$PID" "$@"; }
# Le pointeur se pose sur l'icône de la barre des menus, puis le menu s'ouvre.
ouvrir_menu() {
    IFS=, read -r bx by bw bh <<<"$BARRE"
    "$PILOTE" souris $(( bx + bw / 2 )) $(( by + bh / 2 )) "${1:-0.7}"
    sleep 0.15
    ordre menu
}

# Textes visés par le pointeur, dans la langue de la scène.
texte() {
    case "$1:$LANGUE" in
        tout:fr) echo "Tout mettre à jour" ;; tout:en) echo "Upgrade All" ;;
        services:*) echo "Services" ;;
        demarrer:fr) echo "Démarrer" ;; demarrer:en) echo "Start" ;;
        arreter:fr) echo "Arrêter" ;; arreter:en) echo "Stop" ;;
        installer:fr) echo "Installer" ;; installer:en) echo "Install" ;;
        *) echo "$1" ;;
    esac
}

# Fenêtre de menu ouverte la plus récente (niveau des menus) : sa capture prend tous les menus ouverts.
fenetre_menu() { "$PILOTE" fenetres "$PID" | awk '$2 == 101 {id=$1} END {print id}'; }

images() { [ "$1" = fr ] && echo "$ROOT/docs/images" || echo "$ROOT/docs/images/$1"; }

# capture <fichier> <id de fenêtre> [ombre|sans-ombre]
capture() {
    local out=$1 window=$2 shadow=${3:-ombre}
    if [ "$shadow" = ombre ]; then screencapture -x -l"$window" "$out"; else screencapture -x -o -l"$window" "$out"; fi
    echo "  $(basename "$(dirname "$out")")/$(basename "$out") $(sips -g pixelWidth -g pixelHeight "$out" | awk '/pixel/ {printf "%s ", $2}')"
}

maintenant() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }

# ---- Captures ----------------------------------------------------------------------------------------------

# Fenêtre de 920 points : la première ouverture enregistre la largeur des colonnes des tableaux.
scene_chauffe() { lancer fr VUE=updates; arreter; }

fenetre_simple() { # fenetre_simple <nom> <vue> <hauteur> [ombre|sans-ombre] [arguments…]
    local name=$1 vue=$2 height=$3 shadow=${4:-ombre}
    for lang in $LANGUES; do
        lancer "$lang" VUE="$vue" HAUTEUR="$height"
        capture "$(images "$lang")/$name.png" "$FENETRE" "$shadow"
    done
}

scene_updates() { fenetre_simple updates updates 612; }
scene_installed() { fenetre_simple installed installed 612; }
scene_settings() { fenetre_simple settings settings 612; }
scene_services() { fenetre_simple services services 470; }
scene_guide_services() { fenetre_simple guide-services services 452 sans-ombre; }
scene_guide_adopt() { fenetre_simple guide-adopt handover 470 sans-ombre; }
scene_guide_settings() { fenetre_simple guide-settings settings 612 sans-ombre; }

scene_search() {
    for lang in $LANGUES; do
        search_une "$lang"
        # Une fenêtre inactive (le clic a manqué) a une ombre plus petite : on recommence une fois.
        [ "$(sips -g pixelWidth "$(images "$lang")/search.png" | awk '/pixel/ {print $2}')" = 2064 ] || search_une "$lang"
    done
}

search_une() {
    local lang=$1
    lancer "$lang" VUE=search HAUTEUR=612
    "$PILOTE" tape "$PID" brave
    sleep 5
    # Un clic sur le premier résultat : la ligne choisie est bleue, la liste a le focus. La fiche
    # élargit la fenêtre, remise ensuite à sa largeur.
    vers Brave 0.3 clic
    sleep 2
    ordre cadre
    sleep 2
    capture "$(images "$lang")/search.png" "$FENETRE"
}

# Le menu pendant une mise à jour : ffmpeg fait, wget en cours (arrêté là le temps de la capture), VLC en attente.
scene_menu() {
    for lang in $LANGUES; do
        lancer "$lang" VUE=aucune JEU=menu PAUSE=wget PAS=0.3
        ordre maj
        sleep 4
        ordre menu
        sleep 2
        capture "$(images "$lang")/menu.png" "$(fenetre_menu)"
    done
}

# Le hero du README et du site : la fenêtre des mises à jour et le menu, avec leur ombre, sur le dégradé
# ambré (scripts/tournage/hero.py).
scene_hero() {
    for lang in $LANGUES; do
        local dir; dir=$(images "$lang")
        lancer "$lang" VUE=updates HAUTEUR=612
        capture "$WORK/hero-fenetre.png" "$FENETRE"
        ordre menu
        sleep 2
        capture "$WORK/hero-menu.png" "$(fenetre_menu)"
        arreter
        python3 "$ROOT/scripts/tournage/hero.py" "$lang" "$WORK/hero-fenetre.png" "$WORK/hero-menu.png" "$dir/hero.jpg"
    done
}

# ---- Vidéos ------------------------------------------------------------------------------------------------

# filmer <nom> <langue> <secondes> <marge> : filme pendant que la scène joue (fonction déroulé_<nom>),
# puis encode en AV1 et en H.264, avec une image fixe prise au moment noté par poser().
filmer() {
    local name=$1 lang=$2 seconds=$3 margin=$4
    local mov=$WORK/$name-$lang.mov log=$WORK/filme.log
    "$PILOTE" filme "$PID" "$mov" "$seconds" ${CADRE_BARRE:+"$BARRE"} >"$log" &
    local filming=$!
    for _ in $(seq 50); do grep -q '^DEBUT' "$log" && break; sleep 0.1; done
    POSE=""
    "deroule_$name"
    wait $filming
    local debut cadre scale offset
    debut=$(awk '/^DEBUT/ {print $2}' "$log")
    offset=$(awk '/^DECALAGE/ {print $2}' "$log")
    cadre=$(awk '/^CADRE/ {print $2, $3, $4, $5}' "$log")
    scale=$(awk '/^ECHELLE/ {print $2}' "$log")
    local at; at=$(echo "${POSE:-$debut} - $debut" | bc)
    encoder "$name" "$lang" "$mov" "$cadre" "$scale" "$margin" "$at" "$offset"
}

poser() { POSE=$(maintenant); }
probe() { ffprobe -v error -select_streams v:0 -show_entries "stream=$2" -of default=nw=1:nk=1 "$1"; }

# encoder <nom> <langue> <mov> "<x y l h>" <échelle> <marge> <instant de l'image fixe> <début de la scène>
encoder() {
    local name=$1 lang=$2 mov=$3 scale=$5 margin=$6 at=$7 offset=$8
    read -r x y w h <<<"$4"
    local dir=$ROOT/site/videos/$lang
    mkdir -p "$dir"
    # Cadre des fenêtres, plus la marge (l'ombre des menus) ; collé en haut de l'écran pour la barre des menus.
    local top=$(( y - margin )); [ $top -lt 0 ] && top=0
    [ "$y" -le 40 ] && top=0
    local left=$(( x - margin )); [ $left -lt 0 ] && left=0
    local cw=$(( (w + x - left + margin) * scale / 2 * 2 )) ch=$(( (h + y - top + margin) * scale / 2 * 2 ))
    local crop="crop=$cw:$ch:$(( left * scale )):$(( top * scale ))"
    # Pas plus de 2080 pixels de large : 1040 points sur le site, deux pixels par point.
    local fit=""; [ $cw -gt 2080 ] && fit=",scale=2080:-2:flags=lanczos"
    local vf="$crop$fit,fps=60,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p"
    local tags=(-colorspace bt709 -color_primaries bt709 -color_trc bt709 -movflags +faststart -an)
    ffmpeg -loglevel error -y -ss "$offset" -i "$mov" -vf "$vf" -c:v libsvtav1 -preset 4 -crf 36 -g 300 "${tags[@]}" "$dir/$name.av1.mp4"
    ffmpeg -loglevel error -y -ss "$offset" -i "$mov" -vf "$vf" -c:v libx264 -preset slow -crf 23 -profile:v high "${tags[@]}" "$dir/$name.h264.mp4"
    ffmpeg -loglevel error -y -ss "$(echo "$offset + $at" | bc)" -i "$mov" -frames:v 1 -vf "$crop$fit" "$dir/$name.png"
    # Taille et niveau AV1 pour le site (le type de la source dit au navigateur s'il sait la lire).
    local vw vh level
    vw=$(probe "$dir/$name.av1.mp4" width); vh=$(probe "$dir/$name.av1.mp4" height); level=$(probe "$dir/$name.av1.mp4" level)
    printf '{"width": %d, "height": %d, "av1": "av01.0.%02dM.08"}\n' "$vw" "$vh" "$level" >"$dir/$name.json"
    echo "  videos/$lang/$name : ${vw}×${vh}, AV1 $(du -k "$dir/$name.av1.mp4" | cut -f1) Ko, H.264 $(du -k "$dir/$name.h264.mp4" | cut -f1) Ko, image à ${at}s"
}

# La mise à jour depuis le menu : la carte, « Tout mettre à jour », la chope qui se remplit, chaque paquet à jour.
scene_maj() {
    for LANGUE in $LANGUES; do
        lancer "$LANGUE" VUE=aucune JEU=maj PAS=0.55
        CADRE_BARRE=1
        ordre decor:menu
        "$PILOTE" souris 1000 500 0.1
        sleep 0.8
        filmer maj "$LANGUE" 17 40
    done
}
deroule_maj() {
    sleep 0.6; ouvrir_menu 0.9
    sleep 1.0
    local bouton; bouton=$("$PILOTE" ou "$PID" "$(texte tout)")
    vers "$(texte tout)" 0.9
    sleep 0.25; ordre carte
    # Puis la main se pose sur la chope, à l'écart des lignes (et de leurs info-bulles).
    sleep 0.5; repos "$bouton" -62 -2
    sleep 2.4; poser
}
# repos "<x y l h>" <dx> <dy> : le pointeur glisse près de ce cadre.
repos() {
    read -r ex ey ew eh <<<"$1"
    "$PILOTE" souris $(( ex + $2 )) $(( ey + eh / 2 + $3 )) 0.7
}

# Les services depuis le menu : démarrer syncthing, voir ses ports, l'arrêter.
scene_services_video() {
    for LANGUE in $LANGUES; do
        lancer "$LANGUE" VUE=aucune JEU=aucun SERVICES=syncthing:arrete
        CADRE_BARRE=1
        ordre decor:menu
        "$PILOTE" souris 1000 500 0.1
        sleep 0.8
        filmer services "$LANGUE" 16.5 40
    done
}
deroule_services() {
    sleep 0.6; ouvrir_menu 0.9
    sleep 0.9; vers "$(texte services)" 0.9
    sleep 0.9; vers syncthing 1.1 h
    # Démarrer, puis Arrêter : chaque fois la première ligne du sous-menu de syncthing.
    sleep 0.9; "$PILOTE" ligne "$PID" 1 0.7 h
    sleep 0.3; ordre activer
    sleep 2.6; poser
    sleep 0.8; "$PILOTE" ligne "$PID" 1 0.3
    sleep 0.3; ordre activer
}

# Rechercher puis installer une app : Rectangle, absent du Mac, installé pour de faux.
scene_recherche() {
    for LANGUE in $LANGUES; do
        lancer "$LANGUE" VUE=search HAUTEUR=612 PAS=0.6
        CADRE_BARRE=""
        ordre decor:fenetre
        "$PILOTE" souris 700 900 0.1
        sleep 0.8
        filmer recherche "$LANGUE" 19 48
    done
}
deroule_recherche() {
    sleep 0.6; "$PILOTE" tape "$PID" rectangle
    sleep 2.0; vers Rectangle 0.9 clic
    sleep 1.4; vers "$(texte installer)" 0.8 clic
    sleep 0.6; "$PILOTE" souris 760 560 0.8
    sleep 4.5; poser
}

# ---- Programme ---------------------------------------------------------------------------------------------

CAPTURES="chauffe updates installed search settings services menu guide_services guide_adopt guide_settings hero"
VIDEOS="maj services_video recherche"
case "${1:-tout}" in
    tout) SCENES="$CAPTURES $VIDEOS" ;;
    captures) SCENES=$CAPTURES ;;
    videos) SCENES=$VIDEOS ;;
    *) SCENES="$*" ;;
esac

mkdir -p "$WORK"
construire
for scene in $SCENES; do
    echo "Scène $scene"
    "scene_$scene"
done
echo "Terminé. Construire le site (python3 site/build.py) et regarder le résultat."
