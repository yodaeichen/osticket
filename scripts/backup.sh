#!/usr/bin/env bash
# Sicherung von osTicket: Datenbank + Konfiguration + Plugins/Sprachpakete + PWA-Daten.
#
#   osticket-backup              Sicherung anlegen (Aufbewahrung: BACKUP_KEEP Stück)
#   osticket-backup --mail       zusätzlich per E-Mail senden
#   osticket-backup --print      nur den Pfad der neuesten Sicherung ausgeben
#   osticket-backup --scheduled  so ruft der Zeitplan (cron) auf: sichert, Mail nur an MAIL_DAYS
#   osticket-backup --install-cron   Zeitplan (neu) anlegen, liest BACKUP_TIME aus der Konfiguration
#
# Mail-/Verschlüsselungs-Einstellungen: /etc/osticket-backup.conf (siehe .env.example)
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"

SEND_MAIL=0; PRINT=0; QUIET=0; SCHEDULED=0; INSTALL_CRON=0
for a in "$@"; do
  case "$a" in
    --mail) SEND_MAIL=1 ;;
    --print) PRINT=1 ;;
    --quiet) QUIET=1 ;;
    --scheduled) SCHEDULED=1; QUIET=1 ;;
    --install-cron) INSTALL_CRON=1 ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) die "Unbekannte Option: $a" ;;
  esac
done

# shellcheck disable=SC1090
if [ -r "$BACKUP_CONF" ]; then . "$BACKUP_CONF"; fi
export BACKUP_PASSWORD="${BACKUP_PASSWORD:-}"
[ "${MAIL_ALWAYS:-0}" = "1" ] && SEND_MAIL=1

if [ "$INSTALL_CRON" = 1 ]; then
  install_backup_cron "${BACKUP_TIME:-02:30}"
  exit 0
fi
if [ "$SCHEDULED" = 1 ] && [ -n "${MAIL_TO:-}" ] && [ -n "${SMTP_HOST:-}" ]; then
  # MAIL_DAYS: Wochentage mit Mailversand (0=So, 1=Mo ... 6=Sa), Standard nur Sonntag
  for d in ${MAIL_DAYS-0}; do
    [ "$d" = "$(date +%w)" ] && SEND_MAIL=1
  done
fi

if [ "$PRINT" = 1 ]; then
  ls -1t "$BACKUP_DIR"/osticket-*.tar.gz* 2>/dev/null | head -n1
  exit 0
fi

load_db
mkdir -p "$BACKUP_DIR"; chmod 700 "$BACKUP_DIR"
STAMP="$(date +%Y-%m-%d_%H%M%S)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE" "${DB_CNF:-}"' EXIT
W="$STAGE/osticket-$STAMP"; mkdir -p "$W/files"

db_defaults_file
log "Sichere Datenbank $DBNAME ..."
mysqldump --defaults-extra-file="$DB_CNF" --single-transaction --routines --default-character-set=utf8mb4 \
  "$DBNAME" | gzip -9 > "$W/db.sql.gz"
[ -s "$W/db.sql.gz" ] || die "Datenbank-Dump ist leer."

cp "$OST_CONF" "$W/files/ost-config.php"
mkdir -p "$W/files/plugins" "$W/files/i18n" "$W/files/pwa"
# Nur nachinstallierte Plugins/Sprachpakete (.phar) – mitgelieferte Dateien kommen mit osTicket selbst
find "$OST_WEB/include/plugins" -maxdepth 1 -name '*.phar' -size +0 -exec cp {} "$W/files/plugins/" \; 2>/dev/null || true
find "$OST_WEB/include/i18n"    -maxdepth 1 -name '*.phar' -size +0 -exec cp {} "$W/files/i18n/" \; 2>/dev/null || true
[ -d "$PWA_DIR" ] && cp -a "$PWA_DIR/." "$W/files/pwa/" 2>/dev/null || true

OSTV="$(ost_version)"
{
  echo "ost_version=$OSTV"
  echo "tool_version=$(app_version)"
  echo "created=$(date -Is)"
  echo "host=$(hostname)"
  echo "db_name=$DBNAME"
} > "$W/INFO"

cat > "$W/LIESMICH.txt" <<EOF
osTicket-Sicherung vom $(date '+%d.%m.%Y %H:%M')  (osTicket $OSTV)

Inhalt:  db.sql.gz     Datenbank (Tickets, Benutzer, Einstellungen, Logos, Anhänge)
         files/        ost-config.php (enthält SECRET_SALT!), Plugins, Sprachpakete, PWA
         INFO          Versionsangaben

Zurückspielen auf einem frischen Container:
  1. Container mit dem Installer anlegen  (oder nur osticket-restore in vorhandenem Container)
  2. Datei in den Container kopieren, dann:
       osticket-restore /pfad/zu/dieser-datei
ACHTUNG: Die Datei enthält Zugangsdaten. Sicher aufbewahren, nicht öffentlich teilen.
EOF

OUT="$BACKUP_DIR/osticket-$STAMP.tar.gz"
tar -C "$STAGE" -czf "$OUT" "osticket-$STAMP"
if [ -n "$BACKUP_PASSWORD" ]; then
  openssl enc -aes-256-cbc -pbkdf2 -salt -pass env:BACKUP_PASSWORD -in "$OUT" -out "$OUT.enc"
  rm -f "$OUT"; OUT="$OUT.enc"
fi
chmod 600 "$OUT"

# Aufbewahrung
# shellcheck disable=SC2012
ls -1t "$BACKUP_DIR"/osticket-*.tar.gz* 2>/dev/null | tail -n +"$((BACKUP_KEEP + 1))" | xargs -r rm -f --

SIZE="$(du -h "$OUT" | cut -f1)"
[ "$QUIET" = 1 ] || log "Sicherung fertig: $OUT ($SIZE)"

if [ "$SEND_MAIL" = 1 ]; then
  [ -n "${MAIL_TO:-}" ] && [ -n "${SMTP_HOST:-}" ] || die "Mailversand nicht konfiguriert ($BACKUP_CONF: MAIL_TO, SMTP_HOST ...)."
  export OUT SIZE MAIL_TO MAIL_FROM SMTP_HOST SMTP_PORT SMTP_SECURITY SMTP_USER SMTP_PASS
  MAIL_FROM="${MAIL_FROM:-}"; SMTP_PORT="${SMTP_PORT:-}"; SMTP_SECURITY="${SMTP_SECURITY:-}"; SMTP_USER="${SMTP_USER:-}"; SMTP_PASS="${SMTP_PASS:-}"
  python3 - <<'PY'
import os, smtplib, ssl
from email.message import EmailMessage
e = os.environ
msg = EmailMessage()
frm = e.get("MAIL_FROM") or e.get("SMTP_USER") or "osticket@localhost"
msg["From"], msg["To"] = frm, e["MAIL_TO"]
msg["Subject"] = "osTicket-Sicherung " + os.path.basename(e["OUT"])
msg.set_content("Anbei die osTicket-Sicherung (%s).\nZurückspielen: osticket-restore <Datei>\n" % e["SIZE"])
with open(e["OUT"], "rb") as f:
    msg.add_attachment(f.read(), maintype="application", subtype="octet-stream",
                       filename=os.path.basename(e["OUT"]))
host, port = e["SMTP_HOST"], int(e.get("SMTP_PORT") or 587)
mode = (e.get("SMTP_SECURITY") or "starttls").lower()
ctx = ssl.create_default_context()
if mode == "ssl":
    s = smtplib.SMTP_SSL(host, port, context=ctx, timeout=60)
else:
    s = smtplib.SMTP(host, port, timeout=60)
    if mode == "starttls":
        s.starttls(context=ctx)
with s:
    if e.get("SMTP_USER"):
        s.login(e["SMTP_USER"], e.get("SMTP_PASS", ""))
    s.send_message(msg)
PY
  log "Sicherung per E-Mail an $MAIL_TO gesendet."
fi
