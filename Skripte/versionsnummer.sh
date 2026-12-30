#!/bin/sh
# Erhöht die Versionsnummer, wenn sich der Code geändert hat, und trägt sie in die fertige App ein.
# Läuft als letzte Build-Phase des App-Targets, also vor dem Signieren.
# Als Code zählen alle Dateien in Hoerbuchverwaltung/ und Config/, auch noch nicht committete.
# Jeder Codestand behält seine Nummer. Die Liste dazu liegt außerhalb des Repositorys,
# damit ein Build keine Änderungen in Git erzeugt und ein neuer Klon weiterzählt.
set -eu

# Die Vorschau in Xcode baut ständig neu und zählt nicht mit.
if [ "${XCODE_RUNNING_FOR_PREVIEWS:-0}" = 1 ]; then exit 0; fi

folder="$HOME/Library/Application Support/$PRODUCT_BUNDLE_IDENTIFIER"
versions="$folder/Versionen"      # je Zeile: Nummer und Prüfsumme des Codes
old_counter="$SRCROOT/.buildnummer" # Zähler der früheren Zählung je Build
plist="$TARGET_BUILD_DIR/$INFOPLIST_PATH"

cd "$SRCROOT"
code=$(find Hoerbuchverwaltung Config -type f ! -name .DS_Store ! -path '*/xcuserdata/*' -print0 \
    | LC_ALL=C sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d ' ' -f 1)

mkdir -p "$folder"
touch "$versions"
number=$(awk -v code="$code" '$2 == code { print $1; exit }' "$versions")
if [ -z "$number" ]; then
    # Weiter nach der höchsten bisherigen Nummer; CURRENT_PROJECT_VERSION ist die Untergrenze.
    number=$( { cat "$versions"; cat "$old_counter" 2>/dev/null || true; echo "$CURRENT_PROJECT_VERSION"; } \
        | awk '$1 + 0 > max { max = $1 + 0 } END { print max + 1 }')
    echo "$number $code" >> "$versions"
fi

/usr/libexec/PlistBuddy \
    -c "Set :CFBundleShortVersionString $MARKETING_VERSION.$number" \
    -c "Set :CFBundleVersion $number" "$plist"
echo "Version: $MARKETING_VERSION.$number"
# Die Datei in der App sorgt dafür, dass Xcode nach einer neuen Nummer auch neu signiert.
echo "$MARKETING_VERSION.$number" > "$SCRIPT_OUTPUT_FILE_1"
