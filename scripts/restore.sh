#!/usr/bin/env bash
# Stellt eine Sicherung wieder her (Datenbank, Konfiguration, Plugins, Sprachpakete, PWA).
#   osticket-restore <datei.tar.gz[.enc]>  [--yes]
# Verschlüsselte Sicherungen: Passwort über BACKUP_PASSWORD oder /etc/osticket-backup.conf.
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"

FILE=""; YES=0
for a in "$@"; do
  case "$a" in
    --yes|-y) YES=1 ;;
    -h|--help) sed -n '2,4p' "$0"; exit 0 ;;
    *) FILE="$a" ;;
  esac
done
[ -n "$FILE" ] && [ -f "$FILE" ] || die "Aufruf: osticket-restore <Sicherungsdatei>"
# shellcheck disable=SC1090
if [ -r "$BACKUP_CONF" ]; then . "$BACKUP_CONF"; fi
export BACKUP_PASSWORD="${BACKUP_PASSWORD:-}"

if [ "$YES" != 1 ]; then
  warn "Die vorhandene osTicket-Datenbank wird ÜBERSCHRIEBEN."
  read -r -p "Fortfahren? [j/N] " ans
  case "$ans" in j|J|y|Y) ;; *) die "Abgebrochen." ;; esac
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ARCH="$FILE"
if [[ "$FILE" == *.enc ]]; then
  [ -n "${BACKUP_PASSWORD:-}" ] || die "Sicherung ist verschlüsselt: BACKUP_PASSWORD setzen."
  openssl enc -d -aes-256-cbc -pbkdf2 -pass env:BACKUP_PASSWORD -in "$FILE" -out "$TMP/a.tar.gz" \
    || die "Entschlüsselung fehlgeschlagen (falsches Passwort?)."
  ARCH="$TMP/a.tar.gz"
fi
tar -C "$TMP" -xzf "$ARCH"
W="$(find "$TMP" -maxdepth 1 -type d -name 'osticket-*' | head -n1)"
[ -n "$W" ] && [ -f "$W/db.sql.gz" ] && [ -f "$W/files/ost-config.php" ] || die "Keine gültige osTicket-Sicherung."
gzip -t "$W/db.sql.gz" || die "Datenbank-Dump ist beschädigt."

BACKUP_OSTV="$(sed -n 's/^ost_version=//p' "$W/INFO")"
log "Sicherung enthält osTicket ${BACKUP_OSTV:-?}"

# Code vorhanden?
[ -d "$OST_WEB" ] && [ -f "$OST_WEB/bootstrap.php" ] || die "osTicket-Code fehlt in $OST_WEB (zuerst Installer/setup ausführen)."

# Zugangsdaten aus der gesicherten Konfiguration -> DB und Benutzer anlegen
load_db "$W/files/ost-config.php"
log "Lege Datenbank $DBNAME und Benutzer $DBUSER an ..."
SQLPASS="${DBPASS//\\/\\\\}"; SQLPASS="${SQLPASS//\'/\\\'}"
db_root <<SQL
DROP DATABASE IF EXISTS \`$DBNAME\`;
CREATE DATABASE \`$DBNAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DBUSER'@'localhost' IDENTIFIED BY '$SQLPASS';
ALTER USER '$DBUSER'@'localhost' IDENTIFIED BY '$SQLPASS';
GRANT ALL PRIVILEGES ON \`$DBNAME\`.* TO '$DBUSER'@'localhost';
FLUSH PRIVILEGES;
SQL

log "Spiele Datenbank zurück ..."
db_defaults_file
trap 'rm -rf "$TMP" "${DB_CNF:-}"' EXIT
gunzip -c "$W/db.sql.gz" | mysql --defaults-extra-file="$DB_CNF" --default-character-set=utf8mb4 "$DBNAME"

log "Stelle Konfiguration, Plugins, Sprachpakete wieder her ..."
[ -f "$OST_CONF" ] && chmod 0644 "$OST_CONF" || true
cp "$W/files/ost-config.php" "$OST_CONF"
mkdir -p "$OST_WEB/include/plugins" "$OST_WEB/include/i18n"
for d in plugins i18n; do
  if compgen -G "$W/files/$d/*.phar" > /dev/null; then
    cp "$W"/files/$d/*.phar "$OST_WEB/include/$d/"
  fi
done
if [ -d "$W/files/pwa" ] && [ -n "$(ls -A "$W/files/pwa" 2>/dev/null)" ]; then
  mkdir -p "$PWA_DIR"; cp -a "$W/files/pwa/." "$PWA_DIR/"
fi
rm -rf "$OST_WEB/setup" 2>/dev/null || true
fix_perms

# Sicherung kann von einer älteren osTicket-Version stammen -> Datenbank angleichen
if [ -x "$(command -v php)" ] && [ -f "$OST_WEB/manage.php" ]; then
  log "Prüfe auf ausstehende Datenbank-Upgrades ..."
  (cd "$OST_WEB" && php manage.php upgrade -s 2>&1 | tail -n 3) || warn "Upgrade-Prüfung meldete einen Fehler."
fi

# PWA wieder einspielen, falls aktiv
if [ -f "$PWA_DIR/pwa.conf" ] && [ -x "$HERE/pwa.sh" ]; then
  "$HERE/pwa.sh" --apply || warn "PWA konnte nicht neu angewendet werden."
fi
command -v systemctl >/dev/null 2>&1 && systemctl reload apache2 2>/dev/null || true
log "Fertig. Anmeldung mit den Zugangsdaten aus der Sicherung."
