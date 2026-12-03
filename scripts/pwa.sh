#!/usr/bin/env bash
# Macht osTicket (Agentenbereich /scp/) als App auf dem Smartphone installierbar (PWA).
#   osticket-pwa --logo /pfad/logo.png [--name "Ticket"] [--color 1f4e79]
#   osticket-pwa --apply     (gespeicherte Einstellungen erneut anwenden, z. B. nach Updates)
#   osticket-pwa --remove    PWA-Anpassungen entfernen
# Einstellungen liegen in $PWA_DIR (werden mitgesichert).
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"

MARK="osticket-pwa"
HEADERS=("$OST_WEB/include/staff/header.inc.php" "$OST_WEB/include/staff/login.header.php")
ACTION="set"; LOGO=""; NAME=""; COLOR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) ACTION="apply" ;;
    --remove) ACTION="remove" ;;
    --logo) LOGO="${2:?}"; shift ;;
    --name) NAME="${2:?}"; shift ;;
    --color) COLOR="${2:?}"; shift ;;
    -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
    *) die "Unbekannte Option: $1" ;;
  esac
  shift
done

remove_patch() {
  for f in "${HEADERS[@]}"; do
    if [ -f "$f" ]; then sed -i "/<!-- $MARK:start -->/,/<!-- $MARK:end -->/d" "$f"; fi
  done
  rm -rf "$OST_WEB/scp/manifest.json" "$OST_WEB/images/pwa"
}

if [ "$ACTION" = "remove" ]; then
  remove_patch; rm -f "$PWA_DIR/pwa.conf"; log "PWA-Anpassungen entfernt."; exit 0
fi

mkdir -p "$PWA_DIR"
if [ "$ACTION" = "set" ]; then
  if [ -n "$LOGO" ]; then
    [ -f "$LOGO" ] || die "Logo nicht gefunden: $LOGO"
    if head -c 512 "$LOGO" | grep -qi '<svg'; then   # SVG -> PNG umwandeln (PHP-GD kann kein SVG)
      command -v rsvg-convert >/dev/null || { log "Installiere librsvg2-bin für SVG-Logos ..."; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq librsvg2-bin >/dev/null; }
      rsvg-convert -w 512 -h 512 "$LOGO" -o "$PWA_DIR/logo.png" || die "SVG-Logo konnte nicht umgewandelt werden."
    else
      cp "$LOGO" "$PWA_DIR/logo.png"
    fi
  fi
  printf 'PWA_NAME=%q\nPWA_COLOR=%q\n' "${NAME:-Ticket}" "${COLOR:-1f4e79}" > "$PWA_DIR/pwa.conf"
fi
[ -f "$PWA_DIR/pwa.conf" ] || die "Keine PWA-Einstellungen vorhanden (zuerst: osticket-pwa --logo ...)."
# shellcheck disable=SC1091
. "$PWA_DIR/pwa.conf"
LOGOARG="-"; [ -f "$PWA_DIR/logo.png" ] && LOGOARG="$PWA_DIR/logo.png"

command -v php >/dev/null || die "php nicht gefunden."
php -r 'exit(extension_loaded("gd")?0:1);' || die "PHP-GD fehlt (apt install php-gd)."

remove_patch
php "$HERE/make-icons.php" "$OST_WEB/images/pwa" "$LOGOARG" "$PWA_NAME" "$PWA_COLOR"

cat > "$OST_WEB/scp/manifest.json" <<EOF
{
  "name": "$PWA_NAME",
  "short_name": "$PWA_NAME",
  "start_url": "/scp/login.php",
  "scope": "/scp/",
  "display": "standalone",
  "background_color": "#$PWA_COLOR",
  "theme_color": "#$PWA_COLOR",
  "icons": [
    {"src": "/images/pwa/icon-192.png", "sizes": "192x192", "type": "image/png"},
    {"src": "/images/pwa/icon-512.png", "sizes": "512x512", "type": "image/png"},
    {"src": "/images/pwa/icon-maskable-512.png", "sizes": "512x512", "type": "image/png", "purpose": "maskable"}
  ]
}
EOF

# Handy-CSS bereitstellen (liegt außerhalb des osTicket-Codes im Projekt und wird bei jedem --apply neu kopiert)
cp "$HERE/../files/pwa/mobile.css" "$OST_WEB/images/pwa/mobile.css"

for f in "${HEADERS[@]}"; do
  [ -f "$f" ] || { warn "Nicht gefunden: $f"; continue; }
  grep -q '<head>' "$f" || { warn "Kein <head> in $f"; continue; }
  SNIP="$(mktemp)"
  {
    echo "<!-- $MARK:start -->"
    # Die Anmeldeseite hat bereits einen viewport-Eintrag, alle Seiten danach nicht
    grep -qi 'name="viewport"' "$f" || echo '<meta name="viewport" content="width=device-width, initial-scale=1">'
    cat <<EOS
<link rel="manifest" href="/scp/manifest.json">
<link rel="apple-touch-icon" href="/images/pwa/apple-touch-icon.png">
<link rel="stylesheet" href="/images/pwa/mobile.css?v=$(cksum < "$OST_WEB/images/pwa/mobile.css" | cut -d" " -f1)">
<meta name="theme-color" content="#$PWA_COLOR">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-title" content="$PWA_NAME">
<!-- $MARK:end -->
EOS
  } > "$SNIP"
  sed -i "/<head>/r $SNIP" "$f"
  rm -f "$SNIP"
done
fix_perms
log "PWA aktiv. Auf dem Smartphone: Seite /scp/login.php öffnen -> 'Zum Startbildschirm hinzufügen'."
