#!/usr/bin/env bash
# Schnelltest: Syntax aller Skripte, Versionskonsistenz, Pflichtdateien.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
fail=0
for f in scripts/*.sh proxmox/install.sh tests/*.sh; do
  bash -n "$f" || { echo "Syntaxfehler: $f"; fail=1; }
done
for f in VERSION OSTICKET_VERSION CHANGELOG.md LICENSE README.md .env.example scripts/make-icons.php files/pwa/mobile.css files/upload-page/index.php scripts/zeit.sh files/zeit/zeit.php files/zeit/zeit.js scripts/deutsch.sh scripts/dashboard.sh scripts/hilfe.sh files/hilfe/hilfe.js files/deutsch/deutsch.py files/deutsch/ergaenzung.php; do
  [ -f "$f" ] || { echo "Fehlt: $f"; fail=1; }
done
V="$(tr -d '[:space:]' < VERSION)"
grep -q "^## $V\$" CHANGELOG.md || { echo "CHANGELOG hat keinen Eintrag für Version $V"; fail=1; }
grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' OSTICKET_VERSION || { echo "OSTICKET_VERSION ungültig"; fail=1; }
command -v php >/dev/null && { php -l scripts/make-icons.php >/dev/null || fail=1; }
[ "$fail" = 0 ] && echo "OK (Version $V)" || exit 1
