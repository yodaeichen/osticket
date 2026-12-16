#!/usr/bin/env bash
# Aktualisiert die Skripte dieses Projekts und (optional) osTicket selbst.
#   osticket-update                 Skripte aktualisieren, osTicket auf die getestete Version bringen
#   osticket-update --scripts       nur die Skripte aktualisieren
#   osticket-update --version v1.18.4   bestimmte osTicket-Version
# Vor jeder osTicket-Änderung wird automatisch eine Sicherung angelegt.
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"
need_root

ONLY_SCRIPTS=0; TARGET=""; NO_SELF=0
while [ $# -gt 0 ]; do
  case "$1" in
    --scripts) ONLY_SCRIPTS=1 ;;
    --no-self) NO_SELF=1 ;;
    --version) TARGET="${2:?Version fehlt}"; shift ;;
    -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
    *) die "Unbekannte Option: $1" ;;
  esac
  shift
done

if [ "$NO_SELF" != 1 ]; then
  log "Aktualisiere Skripte aus $REPO ($BRANCH) ..."
  T="$(mktemp -d)"
  curl -fsSL "https://github.com/$REPO/archive/refs/heads/$BRANCH.tar.gz" | tar -xz -C "$T" --strip-components=1 \
    || die "Download der Skripte fehlgeschlagen."
  mkdir -p "$APP_DIR"
  cp -a "$T/." "$APP_DIR/"
  rm -rf "$T"
  chmod +x "$APP_DIR"/scripts/*.sh
  log "Skripte jetzt auf Version $(app_version)."
  # mit den neuen Skripten fortfahren
  [ "$ONLY_SCRIPTS" = 1 ] && exit 0
  exec "$APP_DIR/scripts/update.sh" --no-self ${TARGET:+--version "$TARGET"}
fi
[ "$ONLY_SCRIPTS" = 1 ] && exit 0

# Zusatzfunktionen (PWA/Handy-Ansicht, Zeiterfassung) nach einem Update bzw. mit neuen Skriptdateien erneut einspielen
reapply_addons() {
  [ -f "$PWA_DIR/pwa.conf" ] && { "$HERE/pwa.sh" --apply || warn "PWA konnte nicht erneuert werden."; }
  [ -f "$PWA_DIR/zeit.on" ] && { "$HERE/zeit.sh" --apply || warn "Zeiterfassung konnte nicht erneuert werden."; }
  [ -f "$PWA_DIR/hilfe.on" ] && { "$HERE/hilfe.sh" --apply || warn "Kontexthilfe konnte nicht erneuert werden."; }
  [ -f "$PWA_DIR/dashboard.on" ] && { "$HERE/dashboard.sh" --apply || warn "Dashboard-Filter konnte nicht erneuert werden."; }
  return 0
}

# Standard-Zeitplan der Sicherung bei jedem Update neu anlegen (auch bei bereits aktueller Version)
"$HERE/backup.sh" --install-cron
"$HERE/upload.sh" --install-cron
ln -sf "$APP_DIR/scripts/proxy.sh" /usr/local/bin/osticket-proxy 2>/dev/null || true
ln -sf "$APP_DIR/scripts/upload.sh" /usr/local/bin/osticket-upload 2>/dev/null || true
ln -sf "$APP_DIR/scripts/zeit.sh" /usr/local/bin/osticket-zeit 2>/dev/null || true
ln -sf "$APP_DIR/scripts/deutsch.sh" /usr/local/bin/osticket-deutsch 2>/dev/null || true
ln -sf "$APP_DIR/scripts/dashboard.sh" /usr/local/bin/osticket-dashboard 2>/dev/null || true
ln -sf "$APP_DIR/scripts/hilfe.sh" /usr/local/bin/osticket-hilfe 2>/dev/null || true

TARGET="${TARGET:-$(tr -d '[:space:]' < "$APP_DIR/OSTICKET_VERSION")}"
CUR="$(ost_version)"; CUR="v${CUR#v}"
log "osTicket installiert: $CUR, Ziel: $TARGET"
if [ "$CUR" = "$TARGET" ]; then
  log "osTicket bereits aktuell."
  reapply_addons   # neues Handy-CSS und Zeiterfassung auch ohne osTicket-Update einspielen
  exit 0
fi

log "Sicherung vor dem Update ..."
"$HERE/backup.sh" --quiet
log "Letzte Sicherung: $("$HERE/backup.sh" --print)"

NEW="$OST_BASE/upload.new"; OLD="$OST_BASE/upload.prev"
fetch_ost "$TARGET" "$NEW"
cp "$OST_CONF" "$NEW/include/ost-config.php"
# Nachinstallierte Plugins/Sprachpakete übernehmen, sofern die neue Version sie nicht selbst mitbringt
for d in plugins i18n; do
  find "$OST_WEB/include/$d" -maxdepth 1 -name '*.phar' -size +0 | while read -r f; do
    [ -e "$NEW/include/$d/$(basename "$f")" ] || cp "$f" "$NEW/include/$d/"
  done
done
rm -rf "$NEW/setup"

command -v systemctl >/dev/null 2>&1 && systemctl stop apache2 2>/dev/null || true
rm -rf "$OLD"; mv "$OST_WEB" "$OLD"; mv "$NEW" "$OST_WEB"
fix_perms

log "Führe Datenbank-Upgrade aus ..."
if ! (cd "$OST_WEB" && php manage.php upgrade); then
  warn "Upgrade fehlgeschlagen – stelle vorherigen Stand wieder her."
  rm -rf "$OST_WEB"; mv "$OLD" "$OST_WEB"
  command -v systemctl >/dev/null 2>&1 && systemctl start apache2 2>/dev/null || true
  die "Zurückgerollt. Datenbank ggf. mit osticket-restore $("$HERE/backup.sh" --print) wiederherstellen."
fi

reapply_addons
command -v systemctl >/dev/null 2>&1 && systemctl start apache2 2>/dev/null || true
check_proxy_config
log "osTicket ist jetzt auf $(ost_version). Alter Code liegt in $OLD (kann später gelöscht werden)."
