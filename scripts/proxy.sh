#!/usr/bin/env bash
# Trägt den Reverse Proxy (z. B. Nginx Proxy Manager) als vertrauenswürdig ein.
#   osticket-proxy 192.168.178.241        eine oder mehrere IPs (mit Komma getrennt)
#   osticket-proxy                        aktuellen Wert anzeigen
# Ab osTicket 1.18.5 wird HTTPS hinter einem Proxy nur erkannt, wenn seine IP hier steht.
# Sonst entsteht eine Weiterleitungsschleife ("Seite kann nicht angezeigt werden").
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$HERE/lib.sh"
if [ $# -eq 0 ]; then
  echo "TRUSTED_PROXIES = '$(cfg_get TRUSTED_PROXIES)'"; exit 0
fi
[ -f "$OST_CONF" ] || die "Konfiguration nicht gefunden: $OST_CONF"
cp "$OST_CONF" "$OST_CONF.bak"
set_trusted_proxy "$1"
if command -v php >/dev/null && ! php -l "$OST_CONF" >/dev/null; then
  cp "$OST_CONF.bak" "$OST_CONF"; die "Syntaxfehler – Änderung zurückgenommen."
fi
command -v systemctl >/dev/null 2>&1 && systemctl reload apache2 2>/dev/null || true
log "TRUSTED_PROXIES = '$(cfg_get TRUSTED_PROXIES)'"
