#!/usr/bin/env bash
# Richtet osTicket in einem (Debian-)Container ein. Wird vom Proxmox-Installer aufgerufen,
# lässt sich aber auch direkt in jedem frischen Debian/Ubuntu ausführen:
#   curl -fsSL https://raw.githubusercontent.com/yodaeichen/osticket/main/scripts/setup.sh | bash
#
# Optionale Variablen:
#   OST_ADMIN_USER / OST_ADMIN_EMAIL / OST_ADMIN_PASS   Administrator (Passwort wird sonst erzeugt)
#   OST_NAME / OST_EMAIL                                 Name und Support-Adresse des Helpdesks
#   RESTORE_FILE=/pfad/sicherung.tar.gz                  statt Neuinstallation eine Sicherung einspielen
#   OSTICKET_VERSION=v1.18.4                             andere osTicket-Version
#   TRUSTED_PROXY=192.168.1.10                           IP des Reverse Proxys (z. B. Nginx Proxy Manager)
set -Eeuo pipefail

REPO="${REPO:-yodaeichen/osticket}"; BRANCH="${BRANCH:-main}"; APP_DIR="${APP_DIR:-/opt/osticket}"

# Falls per curl | bash gestartet: Projekt zuerst herunterladen und von dort weiterlaufen
SELF="${BASH_SOURCE[0]:-}"
if [ -z "$SELF" ] || [ ! -f "$(dirname "$SELF")/lib.sh" ]; then
  [ "$(id -u)" -eq 0 ] || { echo "Bitte als root ausführen." >&2; exit 1; }
  command -v curl >/dev/null || { apt-get update -qq && apt-get install -y -qq curl ca-certificates; }
  mkdir -p "$APP_DIR"
  curl -fsSL "https://github.com/$REPO/archive/refs/heads/$BRANCH.tar.gz" | tar -xz -C "$APP_DIR" --strip-components=1
  exec bash "$APP_DIR/scripts/setup.sh" "$@"
fi

HERE="$(cd "$(dirname "$SELF")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"
need_root
export DEBIAN_FRONTEND=noninteractive
trap 'warn "Setup bei Zeile $LINENO abgebrochen."' ERR

OSTV="${OSTICKET_VERSION:-$(tr -d '[:space:]' < "$HERE/../OSTICKET_VERSION")}"

log "Installiere Pakete ..."
apt-get update -qq
apt-get install -y -qq apache2 mariadb-server curl unzip ca-certificates openssl python3 cron \
  php libapache2-mod-php php-cli php-mysql php-gd php-intl php-mbstring php-xml php-curl php-zip php-apcu
# php-imap gibt es nicht in jeder Debian-Version – nicht kritisch (OAuth2/IMAP läuft über das Plugin)
apt-get install -y -qq php-imap >/dev/null 2>&1 || warn "php-imap nicht verfügbar – wird übersprungen."
systemctl enable --now mariadb apache2 >/dev/null

PHPV="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
log "PHP $PHPV"
INI_DIR="/etc/php/$PHPV/apache2/conf.d"
[ -d "$INI_DIR" ] && printf 'upload_max_filesize=20M\npost_max_size=25M\nmemory_limit=256M\nmax_execution_time=120\n' > "$INI_DIR/99-osticket.ini"

# Projekt-Skripte dauerhaft bereitstellen und Kommandos anlegen
if [ "$(cd "$HERE/.." && pwd)" != "$APP_DIR" ]; then
  mkdir -p "$APP_DIR"; cp -a "$HERE/../." "$APP_DIR/"
fi
chmod +x "$APP_DIR"/scripts/*.sh
for c in backup restore update pwa proxy upload zeit deutsch dashboard hilfe; do ln -sf "$APP_DIR/scripts/$c.sh" "/usr/local/bin/osticket-$c"; done

mkdir -p "$OST_BASE"
fetch_ost "$OSTV" "$OST_WEB"
rm -f "$OST_WEB/include/ost-config.php"

cat > /etc/apache2/sites-available/osticket.conf <<EOF
<VirtualHost *:80>
    DocumentRoot $OST_WEB
    <Directory $OST_WEB>
        Options -Indexes +FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>
    ErrorLog \${APACHE_LOG_DIR}/osticket-error.log
    CustomLog \${APACHE_LOG_DIR}/osticket-access.log combined
</VirtualHost>
EOF
a2dissite 000-default >/dev/null 2>&1 || true
a2ensite osticket >/dev/null
a2enmod rewrite >/dev/null 2>&1 || true
systemctl restart apache2

# Tägliche Sicherung und osTicket-Cron (Mails abholen)
cat > /etc/cron.d/osticket <<EOF
*/5 * * * * $WEB_USER php $OST_WEB/api/cron.php >/dev/null 2>&1
EOF
chmod 644 /etc/cron.d/osticket
[ -f "$BACKUP_CONF" ] || { cp "$HERE/../.env.example" "$BACKUP_CONF"; chmod 600 "$BACKUP_CONF"; }
"$HERE/backup.sh" --install-cron
"$HERE/upload.sh" --install-cron

IP="$(hostname -I 2>/dev/null | awk '{print $1}')"

if [ -n "${RESTORE_FILE:-}" ]; then
  log "Spiele Sicherung ein: $RESTORE_FILE"
  "$HERE/restore.sh" --yes "$RESTORE_FILE"
  systemctl reload apache2
  log "Wiederherstellung abgeschlossen: http://$IP/scp/"
  exit 0
fi

# ---- Neuinstallation: Datenbank + automatische Web-Installation ----
DBN=osticket; DBU=osticket; DBP="$(gen_pw 24)"
db_root <<SQL
CREATE DATABASE IF NOT EXISTS \`$DBN\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DBU'@'localhost' IDENTIFIED BY '$DBP';
ALTER USER '$DBU'@'localhost' IDENTIFIED BY '$DBP';
GRANT ALL PRIVILEGES ON \`$DBN\`.* TO '$DBU'@'localhost';
FLUSH PRIVILEGES;
SQL

AU="${OST_ADMIN_USER:-ostadmin}"; AE="${OST_ADMIN_EMAIL:-admin@example.com}"; AP="${OST_ADMIN_PASS:-$(gen_pw 16)Aa1}"
HN="${OST_NAME:-Helpdesk}"; HE="${OST_EMAIL:-helpdesk@example.com}"

cp "$OST_WEB/include/ost-sampleconfig.php" "$OST_CONF"
chmod 0666 "$OST_CONF"; chown "$WEB_USER": "$OST_CONF"

log "Führe die osTicket-Installation durch ..."
CJ="$(mktemp)"; URL="http://127.0.0.1/setup/install.php"
curl -fsS -c "$CJ" -b "$CJ" -o /dev/null "$URL"
RESP="$(curl -sS -c "$CJ" -b "$CJ" -X POST "$URL" \
  --data-urlencode "s=install" --data-urlencode "name=$HN" --data-urlencode "email=$HE" \
  --data-urlencode "lang_id=en_US" --data-urlencode "fname=Admin" --data-urlencode "lname=User" \
  --data-urlencode "admin_email=$AE" --data-urlencode "username=$AU" \
  --data-urlencode "passwd=$AP" --data-urlencode "passwd2=$AP" \
  --data-urlencode "prefix=ost_" --data-urlencode "dbhost=localhost" --data-urlencode "dbname=$DBN" \
  --data-urlencode "dbuser=$DBU" --data-urlencode "dbpass=$DBP" --data-urlencode "timezone=Europe/Berlin")"
rm -f "$CJ"
if ! echo "$RESP" | grep -qi "Congratulations"; then
  echo "$RESP" | sed 's/<[^>]*>//g' | grep -iE 'error|fehler|invalid|unable|required' | head -n 5 >&2 || true
  die "osTicket-Installation nicht erfolgreich (siehe Meldungen oben)."
fi

rm -rf "$OST_WEB/setup"
chmod 0644 "$OST_CONF"
[ -n "${TRUSTED_PROXY:-}" ] && set_trusted_proxy "$TRUSTED_PROXY"
fix_perms

ACC=/root/osticket-zugang.txt
{
  echo "osTicket Zugangsdaten ($(date '+%d.%m.%Y'))"
  echo "Agentenbereich: http://$IP/scp/"
  echo "Benutzer:       $AU"
  echo "Passwort:       $AP"
  echo "Datenbank:      $DBN / $DBU / $DBP"
} > "$ACC"; chmod 600 "$ACC"

log "Fertig!  Agentenbereich: http://$IP/scp/   Benutzer: $AU   Passwort: $AP"
log "Zugangsdaten gespeichert in $ACC. Befehle: osticket-backup, osticket-restore, osticket-update, osticket-pwa, osticket-zeit, osticket-deutsch, osticket-dashboard, osticket-hilfe"
