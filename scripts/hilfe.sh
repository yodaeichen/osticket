#!/usr/bin/env bash
# Kontexthilfe im Agentenbereich: F1 bzw. der Link "Hilfe" öffnet den passenden FAQ-Bereich der Wissensdatenbank.
#   osticket-hilfe --apply                 aktivieren (auch nach Updates erneut anwenden)
#   osticket-hilfe --list                  Seiten und aktuelle Ziele anzeigen
#   osticket-hilfe --set SEITE ZIEL        ZIEL = FAQ-Nummer (z. B. 12), Adresse (https://… oder /scp/…) oder Suchbegriff
#   osticket-hilfe --unset SEITE           zurück zum Standard (Suche nach dem Seitennamen)
#   osticket-hilfe --remove                abschalten
# Seiten: tickets ticket ticket-neu zeit-buchen zeit-auswertung zeit-projekte dashboard benutzer aufgaben
#         wissensdatenbank profil agentenverzeichnis admin
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"

MARK="osticket-hilfe"
HEADER="$OST_WEB/include/staff/header.inc.php"
FLAG="$PWA_DIR/hilfe.on"
MAPFILE="$PWA_DIR/hilfe.json"      # liegt bei den PWA-Einstellungen und wird mitgesichert
KEYS="tickets ticket ticket-neu zeit-buchen zeit-auswertung zeit-projekte dashboard benutzer aufgaben wissensdatenbank profil agentenverzeichnis admin"

remove_patch() {
  [ -f "$HEADER" ] && sed -i "/<!-- $MARK:start -->/,/<!-- $MARK:end -->/d" "$HEADER"
  rm -rf "$OST_WEB/images/hilfe"
  return 0
}
mapjson() {   # MAPFILE lesen/ändern: mapjson get|set KEY VAL|unset KEY
  php -r '
  $f = $argv[1]; $a = $argv[2]; $m = is_file($f) ? (json_decode(file_get_contents($f), true) ?: array()) : array();
  if ($a == "set") { $v = $argv[4]; $m[$argv[3]] = ctype_digit($v) ? (int)$v : $v; }
  if ($a == "unset") unset($m[$argv[3]]);
  if ($a != "get") file_put_contents($f, json_encode((object)$m, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRETTY_PRINT));
  echo json_encode((object)$m, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);' "$MAPFILE" "$@"
}
publish_map() {
  mkdir -p "$OST_WEB/images/hilfe"
  if [ -f "$MAPFILE" ]; then cp "$MAPFILE" "$OST_WEB/images/hilfe/map.json"; else echo '{}' > "$OST_WEB/images/hilfe/map.json"; fi
}

ACTION="apply"; KEY=""; VAL=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) ACTION="apply" ;;
    --remove) ACTION="remove" ;;
    --list) ACTION="list" ;;
    --set) ACTION="set"; KEY="${2:-}"; VAL="${3:-}"; shift 2 || true; shift || true; continue ;;
    --unset) ACTION="unset"; KEY="${2:-}"; shift || true ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) die "Unbekannte Option: $1" ;;
  esac
  shift
done

check_key() { case " $KEYS " in *" $KEY "*) ;; *) die "Unbekannte Seite: '$KEY'. Möglich: $KEYS" ;; esac; }
need_root

case "$ACTION" in
  list)
    CUR="$(mapjson get)"
    for k in $KEYS; do
      v="$(php -r '$m=json_decode($argv[1],true); echo isset($m[$argv[2]]) ? $m[$argv[2]] : "";' "$CUR" "$k")"
      printf '  %-20s %s\n' "$k" "${v:-(Standard: Suche in der Wissensdatenbank)}"
    done
    exit 0 ;;
  set)
    check_key; [ -n "$VAL" ] || die "Ziel fehlt. Beispiel: osticket-hilfe --set zeit-buchen 12"
    mkdir -p "$PWA_DIR"; mapjson set "$KEY" "$VAL" >/dev/null
    [ -f "$FLAG" ] && publish_map
    log "Hilfe für '$KEY' -> $VAL"; exit 0 ;;
  unset)
    check_key; mapjson unset "$KEY" >/dev/null; [ -f "$FLAG" ] && publish_map
    log "Hilfe für '$KEY' wieder auf Standard."; exit 0 ;;
  remove)
    remove_patch; rm -f "$FLAG"; log "Kontexthilfe abgeschaltet."; exit 0 ;;
esac

[ -f "$HEADER" ] || die "osTicket nicht gefunden: $HEADER"
grep -q '<head>' "$HEADER" || die "Kein <head> in $HEADER"
remove_patch
mkdir -p "$OST_WEB/images/hilfe" "$PWA_DIR"
cp "$HERE/../files/hilfe/hilfe.js" "$OST_WEB/images/hilfe/hilfe.js"
publish_map
SUM="$(cksum < "$OST_WEB/images/hilfe/hilfe.js" | cut -d' ' -f1)"
SNIP="$(mktemp)"
printf '<!-- %s:start -->\n<script src="/images/hilfe/hilfe.js?v=%s" defer></script>\n<!-- %s:end -->\n' "$MARK" "$SUM" "$MARK" > "$SNIP"
sed -i "/<head>/r $SNIP" "$HEADER"
rm -f "$SNIP"
touch "$FLAG"
fix_perms
log "Kontexthilfe aktiv: F1 oder 'Hilfe' oben rechts öffnet die passende FAQ. Ziele festlegen: osticket-hilfe --list / --set"
