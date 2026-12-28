#!/bin/sh
# Construit build/Brasseur.app ; avec « install », le copie dans ~/Applications et le relance.
set -eu
cd "$(dirname "$0")/.."

# SDK de macOS : celui des outils d'Apple installés, le plus récent. Depuis le SDK 27, SwiftUI a besoin d'un module
# (SwiftUIMacros) absent des Command Line Tools : sans Xcode, on prend le SDK le plus récent qui s'en passe.
# Ça ne change rien pour les utilisateurs : la version minimale de macOS est dans Package.swift.
# Pour en choisir un autre : SDKROOT=/chemin/MacOSX….sdk scripts/build.sh
can_build() {
    ! grep -rqs 'type: "StateMacro"' "$1/System/Library/Frameworks/SwiftUI.framework/Versions/A/Modules" \
        "$1/System/Library/Frameworks/SwiftUICore.framework/Versions/A/Modules"
}
TOOLS=$(xcode-select -p)
if [ -z "${SDKROOT:-}" ]; then
    SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
    case "$TOOLS" in *CommandLineTools*)
        if ! can_build "$SDKROOT" && [ -z "$(find "$TOOLS/usr/lib/swift" -name 'libSwiftUIMacros.dylib' 2>/dev/null)" ]; then
            SDKROOT=
            for sdk in $(find "$TOOLS/SDKs" -maxdepth 1 -type d -name 'MacOSX[0-9]*.sdk' | sort -rV); do
                if can_build "$sdk"; then SDKROOT=$sdk; break; fi
            done
            if [ -z "$SDKROOT" ]; then
                echo "Aucun SDK utilisable avec les Command Line Tools : installez Xcode, puis lancez sudo xcode-select -s /Applications/Xcode.app" >&2
                exit 1
            fi
        fi ;;
    esac
fi
export SDKROOT
SDK_VERSION=$(/usr/libexec/PlistBuddy -c "Print :Version" "$SDKROOT/SDKSettings.plist")
echo "SDK macOS $SDK_VERSION"

swift build -c release

APP=build/Brasseur.app
ICON=build/AppIcon.icns
if [ ! -f "$ICON" ]; then
    rm -rf build/AppIcon.iconset && mkdir -p build/AppIcon.iconset
    # Icône : dessin original Resources/AppIcon.svg, rendu en PNG 1024 (Resources/AppIcon-1024.png).
    cp Resources/AppIcon-1024.png build/icon-1024.png
    for s in 16 32 128 256 512; do
        sips -z $s $s build/icon-1024.png --out build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
        sips -z $((s * 2)) $((s * 2)) build/icon-1024.png --out build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
    done
    iconutil -c icns build/AppIcon.iconset -o "$ICON"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Brasseur" "$APP/Contents/MacOS/Brasseur"
# Certaines versions de Swift inscrivent la version minimale de macOS à la place de celle du SDK, et macOS donnerait
# alors à Brasseur l'apparence d'une app ancienne.
BINARY="$APP/Contents/MacOS/Brasseur"
if ! vtool -show-build "$BINARY" | grep -q "sdk $SDK_VERSION\$"; then
    MINIMUM=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)
    vtool -set-build-version macos "$MINIMUM" "$SDK_VERSION" -replace -output "$BINARY.sdk" "$BINARY" 2>/dev/null
    chmod 755 "$BINARY.sdk" && mv "$BINARY.sdk" "$BINARY"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
# Les nouveautés, lues par la section « Nouveautés » de la fenêtre (WhatsNew.swift).
cp CHANGELOG.md CHANGELOG.fr.md "$APP/Contents/Resources/"
# Langues déclarées : macOS choisit selon la langue du système (les textes sont dans Localization.swift).
for lang in en fr; do mkdir -p "$APP/Contents/Resources/$lang.lproj" && : > "$APP/Contents/Resources/$lang.lproj/InfoPlist.strings"; done
# Version fournie par la CI (tag v1.2.3 → 1.2.3) ; sinon celle de Info.plist.
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
    [ -n "${BUILD_NUMBER:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
fi
# Signature avec le certificat du projet : macOS reconnaît alors Brasseur à son identifiant et à ce certificat,
# et garde ses autorisations (Accès complet au disque, Gestion des apps) d'une version à l'autre.
# Signé ad hoc, il ne le reconnaîtrait qu'à l'empreinte de son code, qui change à chaque version.
# Sans le certificat, signature ad hoc ; REQUIRE_SIGNING=1 (la CI, pour une release) en fait une erreur.
IDENTITY="Brasseur Code Signing"
if security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
    codesign --force --timestamp=none --sign "$IDENTITY" "$APP"
elif [ "${REQUIRE_SIGNING:-}" = "1" ]; then
    echo "Certificat « $IDENTITY » introuvable : release impossible." >&2
    exit 1
else
    echo "Certificat « $IDENTITY » introuvable : signature ad hoc (macOS oubliera les autorisations à chaque version)."
    codesign --force --sign - "$APP"
fi
echo "Construit : $APP"

if [ "${1:-}" = "install" ]; then
    DEST="$HOME/Applications/Brasseur.app"
    pkill -x Brasseur 2>/dev/null && sleep 1 || true
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Installé et lancé : $DEST"
fi
