#!/usr/bin/env bash
# Stellt osTicket vollständig auf Deutsch um: Hilfethemen, Formulare, Warteschlangen, Status, Abteilungen,
# Antwortvorlagen, Seiten (Startseite usw.) und die E-Mail-Vorlagen (Benachrichtigungen, Auto-Antworten).
#   osticket-deutsch              umstellen (vorher wird automatisch gesichert)
#   osticket-deutsch --dry-run    nur anzeigen, was umgestellt würde
# Voraussetzung: das deutsche Sprachpaket ist in osTicket installiert (Admin -> Verwalten -> Sprachpakete).
# Es werden nur unveränderte englische Standardtexte ersetzt; eigene Änderungen bleiben erhalten.
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"

LANGCODE="${LANGCODE:-de}"; DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --lang) LANGCODE="${2:?Sprache fehlt}"; shift ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) die "Unbekannte Option: $1" ;;
  esac
  shift
done
need_root
case "$LANGCODE" in *[!a-zA-Z_]*|"") die "Ungültige Sprache: $LANGCODE" ;; esac

I18N="$OST_WEB/include/i18n"
PACK=""
[ -f "$I18N/$LANGCODE.phar" ] && PACK="$I18N/$LANGCODE.phar"
[ -z "$PACK" ] && [ -d "$I18N/$LANGCODE" ] && PACK="$I18N/$LANGCODE"
[ -n "$PACK" ] || die "Sprachpaket '$LANGCODE' nicht gefunden ($I18N/$LANGCODE.phar). Zuerst in osTicket installieren: Admin -> Verwalten -> Sprachpakete (oder die Datei mit osticket-upload hochladen)."
[ -d "$I18N/en_US" ] || die "Originaldaten fehlen: $I18N/en_US"
command -v php >/dev/null || die "php nicht gefunden."
command -v mysql >/dev/null || die "mysql-Client nicht gefunden."
python3 -c 'import yaml' 2>/dev/null || { log "Installiere python3-yaml ..."; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3-yaml >/dev/null; }

load_db
PREFIX="$(cfg_get TABLE_PREFIX)"; PREFIX="${PREFIX:-ost_}"
db_defaults_file
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP" "$DB_CNF"' EXIT

if [ -d "$PACK" ]; then cp -a "$PACK" "$TMP/pack"
else php -d phar.readonly=0 -r '(new Phar($argv[1]))->extractTo($argv[2], null, true);' "$PACK" "$TMP/pack" || die "Sprachpaket konnte nicht gelesen werden."; fi
[ -f "$TMP/pack/help_topic.yaml" ] || die "Das Sprachpaket enthält keine Standarddaten (help_topic.yaml)."

if [ "$DRY" = 1 ]; then
  log "Prüfung (es wird nichts geändert):"
  python3 "$HERE/../files/deutsch/deutsch.py" --en "$I18N/en_US" --de "$TMP/pack" --prefix "$PREFIX" --lang "$LANGCODE" \
    --defaults-file "$DB_CNF" --db "$DBNAME" --dry-run
  N="$(php -d phar.readonly=0 "$HERE/../files/deutsch/ergaenzung.php" "$PACK" --dry-run 2>/dev/null || echo 0)"
  printf '  %-23s %s würden ergänzt\n' "Fehlende Übersetzungen:" "${N:-0}"
  exit 0
fi

log "Sicherung vor der Umstellung ..."
"$HERE/backup.sh" --quiet || warn "Sicherung nicht möglich – fahre trotzdem fort."
log "Ergänze fehlende Übersetzungen im Sprachpaket (Dashboard-Legende, Zeitspannen) ..."
[ -f "$PACK" ] && cp -n "$PACK" "$PACK.bak-vor-deutsch" 2>/dev/null
N="$(php -d phar.readonly=0 "$HERE/../files/deutsch/ergaenzung.php" "$PACK" 2>/dev/null)" || warn "Sprachpaket konnte nicht ergänzt werden."
log "  ${N:-0} Texte ergänzt."
# PHP-Erweiterung intl: ohne sie erscheinen Datumsangaben englisch ("November 16, 2026")
if ! php -m | grep -qi '^intl$'; then
  log "Installiere php-intl (deutsche Datumsangaben) ..."
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq php-intl >/dev/null 2>&1 || warn "php-intl konnte nicht installiert werden."
fi
log "Stelle Hilfethemen, Formulare, Warteschlangen, Status und weitere Texte auf Deutsch um ..."
python3 "$HERE/../files/deutsch/deutsch.py" --en "$I18N/en_US" --de "$TMP/pack" --prefix "$PREFIX" --lang "$LANGCODE" \
  --defaults-file "$DB_CNF" --db "$DBNAME"

# Deutsche E-Mail-Vorlagen: eine Vorlagengruppe mit der Sprache "de" liest ihre Texte direkt aus dem Sprachpaket
log "Richte die deutschen E-Mail-Vorlagen ein ..."
MYSQL=(mysql --defaults-extra-file="$DB_CNF" --default-character-set=utf8mb4 -N -B "$DBNAME")
OLD="$("${MYSQL[@]}" -e "SELECT value FROM ${PREFIX}config WHERE namespace='core' AND \`key\`='default_template_id' LIMIT 1")"
NEWID="$("${MYSQL[@]}" -e "SELECT tpl_id FROM ${PREFIX}email_template_group WHERE lang='$LANGCODE' ORDER BY tpl_id LIMIT 1")"
if [ -z "$NEWID" ]; then
  "${MYSQL[@]}" -e "INSERT INTO ${PREFIX}email_template_group (isactive, name, lang, notes, created, updated) VALUES (1, 'Deutsch', '$LANGCODE', 'Deutsche Standardtexte aus dem Sprachpaket (angelegt von osticket-deutsch).', NOW(), NOW())"
  NEWID="$("${MYSQL[@]}" -e "SELECT tpl_id FROM ${PREFIX}email_template_group WHERE lang='$LANGCODE' ORDER BY tpl_id DESC LIMIT 1")"
fi
case "$NEWID" in ""|*[!0-9]*) die "Deutsche Vorlagengruppe konnte nicht angelegt werden." ;; esac
"${MYSQL[@]}" -e "UPDATE ${PREFIX}config SET value='$NEWID' WHERE namespace='core' AND \`key\`='default_template_id'"
"${MYSQL[@]}" -e "UPDATE ${PREFIX}department SET tpl_id=$NEWID WHERE tpl_id<>$NEWID"
# Systemsprache auf Deutsch (Kundenportal, Benachrichtigungen)
"${MYSQL[@]}" -e "UPDATE ${PREFIX}config SET value='$LANGCODE' WHERE namespace='core' AND \`key\`='system_language'"

command -v systemctl >/dev/null 2>&1 && systemctl reload apache2 2>/dev/null || true
log "Fertig. Zum Prüfen: neues Testticket im Kundenportal anlegen – Bestätigungsmail und Formular sind jetzt deutsch."
log "Hinweis: Die bisherige englische Vorlagengruppe bleibt erhalten (Admin -> E-Mails -> Vorlagen), falls du dort eigene Änderungen hattest."
