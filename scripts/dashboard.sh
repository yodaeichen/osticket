#!/usr/bin/env bash
# Dashboard "Ticket-Aktivität": nur ausgewählte Ereignisse im Diagramm und in der Legende anzeigen.
#   osticket-dashboard --apply [--events a,b,c]   aktivieren (Standard: created,assigned,closed,reopened,overdue,transferred)
#   osticket-dashboard --remove                   wieder alle Ereignisse anzeigen
#   osticket-dashboard --list                     alle möglichen Ereignisnamen anzeigen
# Ereignisnamen (englisch): created assigned closed reopened overdue transferred edited deleted
#   collab merged linked unlinked referred
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"

FILE="$OST_WEB/include/class.report.php"
FLAG="$PWA_DIR/dashboard.on"
MARK="osticket-dashboard"
DEFAULT="created,assigned,closed,reopened,overdue,transferred"
ALL="created assigned closed reopened overdue transferred edited deleted collab merged linked unlinked referred"

ACTION="apply"; EVENTS=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) ACTION="apply" ;;
    --remove) ACTION="remove" ;;
    --list) echo "$ALL" | tr ' ' '\n'; exit 0 ;;
    --events) shift; EVENTS="${1:-}" ;;
    -h|--help) sed -n '2,7p' "$0"; exit 0 ;;
    *) die "Unbekannte Option: $1" ;;
  esac
  shift
done

need_root
[ -f "$FILE" ] || die "osTicket nicht gefunden: $FILE"

remove_patch() { sed -i "/$MARK:start/d" "$FILE"; }

if [ "$ACTION" = "remove" ]; then
  remove_patch; rm -f "$FLAG"; log "Dashboard zeigt wieder alle Ereignisse."; exit 0
fi

[ -z "$EVENTS" ] && [ -f "$FLAG" ] && EVENTS="$(tr -d ' \n' < "$FLAG")"
EVENTS="${EVENTS:-$DEFAULT}"
EVENTS="$(echo "$EVENTS" | tr -d ' ')"
for e in $(echo "$EVENTS" | tr ',' ' '); do
  case " $ALL " in *" $e "*) ;; *) die "Unbekanntes Ereignis: $e (siehe osticket-dashboard --list)" ;; esac
done

remove_patch
php -r '
$f = $argv[1]; $ev = explode(",", $argv[2]); $mark = $argv[3];
$s = file_get_contents($f);
$p = strpos($s, "function getPlotData");
if ($p === false) { fwrite(STDERR, "getPlotData nicht gefunden\n"); exit(1); }
if (!preg_match("/\\\$event_ids = \\w+::getIds\\(\\);/", $s, $m, PREG_OFFSET_CAPTURE, $p)) { fwrite(STDERR, "getIds-Aufruf nicht gefunden\\n"); exit(1); }
$needle = $m[0][0]; $q = $m[0][1];
$list = "array(" . implode(",", array_map(function ($x) { return "\x27" . $x . "\x27"; }, $ev)) . ")";
$ins = "\n        /* $mark:start */ \$event_ids = array_intersect_key(\$event_ids, array_flip($list)) ?: \$event_ids; /* $mark:end */";
$s = substr($s, 0, $q + strlen($needle)) . $ins . substr($s, $q + strlen($needle));
file_put_contents($f, $s);
' "$FILE" "$EVENTS" "$MARK" || die "Patch fehlgeschlagen."
php -l "$FILE" >/dev/null || { remove_patch; die "Syntaxfehler nach dem Patch – zurückgenommen."; }
echo "$EVENTS" > "$FLAG"
log "Dashboard zeigt nur noch: $EVENTS"
command -v systemctl >/dev/null 2>&1 && systemctl reload apache2 2>/dev/null || true
