#!/usr/bin/env bash
# Temporäre Upload-Seite für Plugins/Sprachpakete (.phar), nur im internen Netz.
#   osticket-upload on [Minuten]   einschalten (Standard 15 Minuten), Passwort wird einmal angezeigt
#   osticket-upload off            ausschalten
#   osticket-upload status         Zustand anzeigen
# Die Seite läuft auf Port 8088 und ist nicht für das Internet gedacht (nicht über Nginx Proxy Manager veröffentlichen).
# shellcheck disable=SC2016
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"

STATE_DIR="${UPLOAD_STATE_DIR:-/var/lib/osticket-upload}"
STATE="$STATE_DIR/state.php"
PORT="${UPLOAD_PORT:-8088}"
APACHE_CONF="${UPLOAD_APACHE_CONF:-/etc/apache2/conf-available/osticket-upload.conf}"
UPLOAD_LOG="${UPLOAD_LOG:-/var/log/osticket-upload.log}"
CRON_UP="${UPLOAD_CRON_FILE:-/etc/cron.d/osticket-upload}"

apache_reload() {
  [ -n "${UPLOAD_NO_APACHE:-}" ] && return 0
  command -v systemctl >/dev/null 2>&1 && systemctl reload apache2 2>/dev/null || true
}

do_off() {
  rm -f "$STATE" "$STATE_DIR/fails.json"
  if [ -z "${UPLOAD_NO_APACHE:-}" ] && command -v a2disconf >/dev/null 2>&1; then
    a2disconf osticket-upload >/dev/null 2>&1 || true
  fi
  apache_reload
  log "Upload-Seite ist aus."
}

do_on() {
  need_root
  local minutes="${1:-15}" pw exp
  [[ "$minutes" =~ ^[0-9]+$ ]] && [ "$minutes" -ge 1 ] && [ "$minutes" -le 120 ] || die "Minuten: 1 bis 120."
  # Apache (www-data) muss die Upload-Seite unter $APP_DIR lesen dürfen
  chmod a+rx "$APP_DIR" "$APP_DIR/files" "$APP_DIR/files/upload-page" 2>/dev/null || true
  chmod a+r "$APP_DIR/files/upload-page/index.php" 2>/dev/null || true
  mkdir -p "$STATE_DIR"; chown "$WEB_USER": "$STATE_DIR" 2>/dev/null || true; chmod 750 "$STATE_DIR"
  touch "$UPLOAD_LOG"; chown "$WEB_USER": "$UPLOAD_LOG" 2>/dev/null || true; chmod 640 "$UPLOAD_LOG"
  pw="$(gen_pw 16)"
  exp=$(( $(date +%s) + minutes * 60 ))
  PW="$pw" EXP="$exp" PL="$OST_WEB/include/plugins" I18="$OST_WEB/include/i18n" LG="$UPLOAD_LOG" php -r '
    echo "<?php return ", var_export([
      "hash" => password_hash(getenv("PW"), PASSWORD_DEFAULT),
      "expires" => (int)getenv("EXP"),
      "plugins" => getenv("PL"), "i18n" => getenv("I18"), "log" => getenv("LG"),
    ], true), ";\n";' > "$STATE"
  chown "root:$WEB_USER" "$STATE" 2>/dev/null || true; chmod 640 "$STATE"

  if [ -z "${UPLOAD_NO_APACHE:-}" ]; then
    cat > "$APACHE_CONF" <<CONF
Listen $PORT
<VirtualHost *:$PORT>
    DocumentRoot $APP_DIR/files/upload-page
    SetEnv UPLOAD_STATE $STATE
    <Directory $APP_DIR/files/upload-page>
        Options -Indexes
        AllowOverride None
        # nur interne Netze (Heimnetz, WireGuard)
        Require ip 127.0.0.1 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16
    </Directory>
    <IfModule mod_php.c>
        php_admin_value upload_max_filesize 60M
        php_admin_value post_max_size 64M
    </IfModule>
    <IfModule mod_php8.c>
        php_admin_value upload_max_filesize 60M
        php_admin_value post_max_size 64M
    </IfModule>
    ErrorLog \${APACHE_LOG_DIR}/osticket-upload-error.log
</VirtualHost>
CONF
    a2enconf osticket-upload >/dev/null
    systemctl restart apache2   # neuer Port: Neustart statt reload
  fi
  local ip; ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
  log "Upload-Seite ist AN für $minutes Minuten:"
  echo "    Adresse:  http://${ip:-<Container-IP>}:$PORT/"
  echo "    Passwort: $pw"
  echo "Ausschalten: osticket-upload off (sonst automatisch nach Ablauf)."
}

do_expire() {
  [ -f "$STATE" ] || exit 0
  local exp; exp="$(php -r '$s = include $argv[1]; echo (int)($s["expires"] ?? 0);' "$STATE" 2>/dev/null || echo 0)"
  [ "$exp" -lt "$(date +%s)" ] && do_off
  exit 0
}

case "${1:-status}" in
  on) do_on "${2:-15}" ;;
  off) need_root; do_off ;;
  --expire) do_expire ;;
  --install-cron)
    printf '* * * * * root %s/scripts/upload.sh --expire >/dev/null 2>&1\n' "$APP_DIR" > "$CRON_UP"
    chmod 644 "$CRON_UP" ;;
  status)
    if [ -f "$STATE" ]; then
      exp="$(php -r '$s = include $argv[1]; echo (int)$s["expires"];' "$STATE")"
      if [ "$exp" -ge "$(date +%s)" ]; then echo "AN, noch $(( (exp - $(date +%s)) / 60 + 1 )) Minuten"; else echo "abgelaufen (wird abgeschaltet)"; fi
    else echo "aus"; fi ;;
  -h|--help) sed -n '2,6p' "$0" ;;
  *) die "Aufruf: osticket-upload on [Minuten] | off | status" ;;
esac
