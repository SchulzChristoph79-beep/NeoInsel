#!/bin/bash
# Baut NeoInsel, legt die App in den Programme-Ordner und startet sie.
cd "$(dirname "$0")" || exit 1
LOG="$PWD/build-log.txt"

if [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

BUILD="$(mktemp -d)"
APP=""
echo "NeoInsel wird gebaut. Das kann ein paar Minuten dauern ..."

if xcodebuild -project NeoInsel.xcodeproj -target NeoInsel -configuration Release \
        SYMROOT="$BUILD/sym" OBJROOT="$BUILD/obj" \
        CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build > "$LOG" 2>&1; then
    APP="$BUILD/sym/Release/NeoInsel.app"
else
    echo
    echo "Das Bauen hat nicht geklappt. Diese Fehler wurden gefunden:"
    grep -E "error:" "$LOG" | sort -u | head -20
    echo
    echo "Sag Claude einfach Bescheid. Die Details stehen in build-log.txt."
    exit 1
fi

TARGET=/Applications
if [ ! -w "$TARGET" ]; then
    TARGET="$HOME/Applications"
    mkdir -p "$TARGET"
fi

pkill -x NeoInsel 2>/dev/null
sleep 1
rm -rf "$TARGET/NeoInsel.app"
if ditto "$APP" "$TARGET/NeoInsel.app" && open "$TARGET/NeoInsel.app"; then
    # Einmalig ins Dock legen, die übrigen Dock-Symbole bleiben unverändert.
    if ! defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q "NeoInsel.app"; then
        defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file://$TARGET/NeoInsel.app/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"
    fi
    # Dock neu laden, damit ein geändertes App-Symbol sofort erscheint.
    touch "$TARGET/NeoInsel.app"
    killall Dock
    echo "Fertig! NeoInsel läuft und liegt in: $TARGET"
    echo "Dieses Fenster kannst du schließen."
else
    echo "Die App konnte nicht installiert oder gestartet werden. Sag Claude Bescheid."
    exit 1
fi
