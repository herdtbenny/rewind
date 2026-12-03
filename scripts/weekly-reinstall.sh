#!/usr/bin/env bash
# Hält die mit kostenloser Apple-ID signierte Rewind-App am Leben: spielt sie per
# WLAN neu aufs iPhone, bevor die 7-Tage-Signatur abläuft.
#
# Gedacht für den launchd-Job de.local.rewind.reinstall, der dieses Skript TÄGLICH
# startet. Neu installiert wird aber nur, wenn die letzte erfolgreiche Installation
# >= DUE_DAYS her ist UND das iPhone gerade per WLAN erreichbar ist. So wird das
# Handy an irgendeinem Tag vor Ablauf erwischt, ohne jeden Tag neu zu bauen.
#
# Von Hand sofort erzwingen:  bash scripts/weekly-reinstall.sh --force
# Anderes iPhone:             REWIND_DEVICE=<UDID> bash scripts/weekly-reinstall.sh
set -uo pipefail

PROJECT_DIR="/Users/bennyHerdt/myApps/rewind"
DEVICE="${REWIND_DEVICE:-00008150-001A790A2185401C}"   # bennys iphone
DUE_DAYS="${REWIND_DUE_DAYS:-6}"
CRITICAL_DAYS="${REWIND_CRITICAL_DAYS:-7}"

STATE_DIR="$HOME/.cache/rewind-reinstall"
STAMP="$STATE_DIR/last-success"
LOG="$STATE_DIR/reinstall.log"
LOCK="$STATE_DIR/lock"
mkdir -p "$STATE_DIR"

# Werkzeuge auffindbar machen (launchd startet mit minimalem PATH)
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.cocoapods-gems/wrapper"
export LANG="${LANG:-en_US.UTF-8}"

log() { printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$LOG"; }
notify() {
  local title="$1" msg="$2"
  /usr/bin/osascript -e "display notification \"${msg//\"/\\\"}\" with title \"${title//\"/\\\"}\"" >/dev/null 2>&1 || true
}
# portabler Timeout (macOS hat kein `timeout`): Sekunden + Befehl
run_to() { perl -e 'alarm shift; exec @ARGV' "$@"; }

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

# Nicht zwei Builds gleichzeitig
if ! mkdir "$LOCK" 2>/dev/null; then
  log "Ein Lauf ist bereits aktiv ($LOCK). Überspringe."
  exit 0
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

# 1) Überhaupt fällig?
now=$(date +%s)
if [ -f "$STAMP" ]; then last=$(cat "$STAMP" 2>/dev/null || echo 0); else last=0; fi
case "$last" in ''|*[!0-9]*) last=0;; esac
age_days=$(( (now - last) / 86400 ))
if [ "$FORCE" -ne 1 ] && [ "$last" -ne 0 ] && [ "$age_days" -lt "$DUE_DAYS" ]; then
  log "Noch gültig (letzte Installation vor ${age_days} Tag(en), Grenze ${DUE_DAYS}). Nichts zu tun."
  exit 0
fi

# 2) iPhone erreichbar? (der Abruf weckt zugleich den WLAN-Tunnel)
log "Fällig (letzte Installation vor ${age_days} Tag(en)). Prüfe iPhone ${DEVICE} ..."
if run_to 40 xcrun devicectl device info details --device "$DEVICE" 2>/dev/null | grep -q "Device State: connected"; then
  log "iPhone erreichbar. Starte Build + Installation ..."
else
  log "iPhone nicht erreichbar (gesperrt / nicht im WLAN?). Überspringe, nächster Versuch beim nächsten Lauf."
  if [ "$age_days" -ge "$CRITICAL_DAYS" ]; then
    notify "Rewind" "Signatur abgelaufen, iPhone war nicht erreichbar. Ins WLAN bringen und entsperren – dann läuft es automatisch."
  fi
  exit 0
fi

# 3) Neu bauen + installieren
cd "$PROJECT_DIR" || { log "Projektordner fehlt: $PROJECT_DIR"; exit 1; }
if bash scripts/install-iphone.sh "$DEVICE" >>"$LOG" 2>&1; then
  echo "$now" > "$STAMP"
  log "Erfolgreich neu installiert. Wieder ~7 Tage gültig."
  notify "Rewind ✅" "Neu installiert — wieder ~7 Tage gültig."
  exit 0
else
  rc=$?
  log "FEHLER beim Build/Installieren (Code ${rc}). Details im Log: ${LOG}"
  notify "Rewind ❌" "Neuinstallation fehlgeschlagen (Code ${rc}). Log prüfen."
  exit "$rc"
fi
