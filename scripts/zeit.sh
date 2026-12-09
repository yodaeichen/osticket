#!/usr/bin/env bash
# Zeiterfassung für osTicket (Agentenbereich: Menüpunkt "Zeit", Seite /scp/zeit.php).
#   osticket-zeit --apply     aktivieren (auch nach Updates erneut anwenden)
#   osticket-zeit --remove    abschalten (die erfassten Zeiten bleiben in der Datenbank erhalten)
# Die Tabellen legt die Seite beim ersten Aufruf selbst an und sie werden mit osticket-backup gesichert.
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"

MARK="osticket-zeit"
HEADER="$OST_WEB/include/staff/header.inc.php"
FLAG="$PWA_DIR/zeit.on"   # liegt bei den PWA-Einstellungen, damit er mitgesichert wird

remove_patch() {
  [ -f "$HEADER" ] && sed -i "/<!-- $MARK:start -->/,/<!-- $MARK:end -->/d" "$HEADER"
  rm -rf "$OST_WEB/scp/zeit.php" "$OST_WEB/images/zeit"
  return 0
}

ACTION="apply"
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) ACTION="apply" ;;
    --remove) ACTION="remove" ;;
    -h|--help) sed -n '2,5p' "$0"; exit 0 ;;
    *) die "Unbekannte Option: $1" ;;
  esac
  shift
done

if [ "$ACTION" = "remove" ]; then
  remove_patch; rm -f "$FLAG"; log "Zeiterfassung abgeschaltet (erfasste Zeiten bleiben in der Datenbank)."; exit 0
fi

[ -f "$HEADER" ] || die "osTicket nicht gefunden: $HEADER"
grep -q '<head>' "$HEADER" || die "Kein <head> in $HEADER"
command -v php >/dev/null || die "php nicht gefunden."

remove_patch
mkdir -p "$OST_WEB/images/zeit" "$PWA_DIR"
cp "$HERE/../files/zeit/zeit.php" "$OST_WEB/scp/zeit.php"
cp "$HERE/../files/zeit/zeit.js" "$OST_WEB/images/zeit/zeit.js"
SUM="$(cksum < "$OST_WEB/images/zeit/zeit.js" | cut -d' ' -f1)"
SNIP="$(mktemp)"
printf '<!-- %s:start -->\n<script src="/images/zeit/zeit.js?v=%s" defer></script>\n<!-- %s:end -->\n' "$MARK" "$SUM" "$MARK" > "$SNIP"
sed -i "/<head>/r $SNIP" "$HEADER"
rm -f "$SNIP"
touch "$FLAG"
fix_perms
log "Zeiterfassung aktiv: im Agentenbereich oben der Menüpunkt 'Zeit' (und im Ticket die Schaltfläche 'Zeit buchen')."
