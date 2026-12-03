#!/usr/bin/env bash
# Richtet den wöchentlichen Auto-Reinstall als launchd-Job ein (oder lädt ihn neu).
# Nutzung:  bash scripts/install-launchd.sh            -> einrichten / aktualisieren
#           bash scripts/install-launchd.sh --remove   -> Job wieder entfernen
set -euo pipefail
cd "$(dirname "$0")/.."

LABEL="de.local.rewind.reinstall"
SRC="$(pwd)/scripts/${LABEL}.plist"
DEST="$HOME/Library/LaunchAgents/${LABEL}.plist"
DOMAIN="gui/$(id -u)"

chmod +x scripts/weekly-reinstall.sh

if [ "${1:-}" = "--remove" ]; then
  launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || true
  rm -f "$DEST"
  echo "Job entfernt."
  exit 0
fi

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/.cache/rewind-reinstall"
cp "$SRC" "$DEST"

# alten Job sauber entladen, dann neu laden
launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$DEST"
launchctl enable "${DOMAIN}/${LABEL}"

echo "Job geladen: ${LABEL}"
echo "Status:      launchctl print ${DOMAIN}/${LABEL} | grep -i state"
echo "Sofort-Test: launchctl kickstart -k ${DOMAIN}/${LABEL}"
echo "Log:         ~/.cache/rewind-reinstall/reinstall.log"
