#!/usr/bin/env bash
# Gemeinsame Funktionen für alle osTicket-Skripte.
# Alle Pfade lassen sich per Umgebungsvariable überschreiben (für Tests).

OST_BASE="${OST_BASE:-/var/www/osticket}"
OST_WEB="${OST_WEB:-$OST_BASE/upload}"
OST_CONF="${OST_CONF:-$OST_WEB/include/ost-config.php}"
PWA_DIR="${PWA_DIR:-$OST_BASE/pwa}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/osticket}"
BACKUP_CONF="${BACKUP_CONF:-/etc/osticket-backup.conf}"
BACKUP_KEEP="${BACKUP_KEEP:-14}"
APP_DIR="${APP_DIR:-/opt/osticket}"
REPO="${REPO:-yodaeichen/osticket}"
BRANCH="${BRANCH:-main}"
WEB_USER="${WEB_USER:-www-data}"

log()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mFehler:\033[0m %s\n' "$*" >&2; exit 1; }

need_root() { [ "$(id -u)" -eq 0 ] || die "Bitte als root ausführen."; }

app_version() { tr -d '[:space:]' < "$APP_DIR/VERSION" 2>/dev/null || echo "unbekannt"; }

# Installierte osTicket-Version aus bootstrap.php lesen (z. B. v1.18.4)
ost_version() {
  sed -n "s/.*THIS_VERSION', *'\([^']*\)'.*/\1/p" "$OST_WEB/bootstrap.php" 2>/dev/null | head -n1
}

# Konfigurationswert aus ost-config.php lesen: cfg_get DBHOST
cfg_get() {
  local file="${2:-$OST_CONF}"
  sed -n "s/^[[:space:]]*define([[:space:]]*['\"]$1['\"][[:space:]]*,[[:space:]]*['\"]\(.*\)['\"][[:space:]]*);.*/\1/p" "$file" | head -n1
}

load_db() {
  local file="${1:-$OST_CONF}"
  [ -r "$file" ] || die "Konfiguration nicht lesbar: $file"
  DBHOST="$(cfg_get DBHOST "$file")"; DBNAME="$(cfg_get DBNAME "$file")"
  DBUSER="$(cfg_get DBUSER "$file")"; DBPASS="$(cfg_get DBPASS "$file")"
  DBHOST="${DBHOST:-localhost}"
  [ -n "$DBNAME" ] && [ -n "$DBUSER" ] || die "DB-Zugangsdaten in $file nicht gefunden."
}

# mysql/mysqldump als Datenbank-Benutzer von osTicket (Passwort nicht in der Prozessliste)
db_defaults_file() {
  DB_CNF="$(mktemp)"; chmod 600 "$DB_CNF"
  printf '[client]\nhost=%s\nuser=%s\npassword="%s"\n' "$DBHOST" "$DBUSER" "$DBPASS" > "$DB_CNF"
}

# Administrativer Zugriff (Unix-Socket als root); über DB_ROOT_CMD überschreibbar
db_root() { ${DB_ROOT_CMD:-mysql} "$@"; }

gen_pw() { head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c "${1:-20}"; }

fetch_ost() {
  # fetch_ost <version> <zielverzeichnis>  -> entpackt den Ordner upload/ dorthin
  local ver="$1" dest="$2" tmp
  tmp="$(mktemp -d)"
  log "Lade osTicket $ver ..."
  if [ -n "${OST_ZIP_FILE:-}" ]; then   # nur für Tests: lokale ZIP-Datei verwenden
    cp "$OST_ZIP_FILE" "$tmp/o.zip"
  else
    curl -fsSL -o "$tmp/o.zip" "https://github.com/osTicket/osTicket/releases/download/$ver/osTicket-$ver.zip" \
      || die "Download von osTicket $ver fehlgeschlagen."
  fi
  unzip -q "$tmp/o.zip" -d "$tmp/x" || die "ZIP defekt."
  [ -d "$tmp/x/upload" ] || die "Unerwartete ZIP-Struktur."
  rm -rf "$dest"; mv "$tmp/x/upload" "$dest"
  rm -rf "$tmp"
}

fix_perms() {
  chown -R "$WEB_USER":"$WEB_USER" "$OST_WEB" 2>/dev/null || true
  [ -f "$OST_CONF" ] && chmod 0644 "$OST_CONF" || true
}
