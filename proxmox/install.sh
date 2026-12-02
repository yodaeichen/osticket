#!/usr/bin/env bash
# osTicket – LXC-Installer für Proxmox VE (auf dem Proxmox-Host als root ausführen):
#   bash -c "$(wget -qO- https://raw.githubusercontent.com/yodaeichen/osticket/main/proxmox/install.sh)"
#
# Anpassbar per Umgebungsvariablen, z. B.:
#   CTID=102 CT_HOSTNAME=osticket MEMORY=2048 DISK=12 IP=192.168.1.50/24 GW=192.168.1.1 bash -c "$(...)"
#   TRUSTED_PROXY=192.168.178.241 bash -c "$(...)"   # IP des Nginx Proxy Managers (nötig für HTTPS ab osTicket 1.18.5)
#   RESTORE_FILE=/root/osticket-2026-01-01.tar.gz bash -c "$(...)"   # statt Neuinstallation Sicherung einspielen
set -Eeuo pipefail

REPO="${REPO:-yodaeichen/osticket}"
BRANCH="${BRANCH:-main}"
CTID="${CTID:-$(pvesh get /cluster/nextid)}"
CT_HOSTNAME="${CT_HOSTNAME:-osticket}"
CORES="${CORES:-2}"
MEMORY="${MEMORY:-2048}"
SWAP="${SWAP:-512}"
DISK="${DISK:-10}"
BRIDGE="${BRIDGE:-vmbr0}"
IP="${IP:-dhcp}"
GW="${GW:-}"
VLAN="${VLAN:-}"
STORAGE="${STORAGE:-}"
RESTORE_FILE="${RESTORE_FILE:-}"
TRUSTED_PROXY="${TRUSTED_PROXY:-}"   # IP des Reverse Proxys (Nginx Proxy Manager), nötig ab osTicket 1.18.5

msg()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31mFehler:\033[0m %s\n' "$*" >&2; }
on_error() { err "Installer bei Zeile $1 abgebrochen. Angelegten Container ggf. mit 'pct destroy $CTID' entfernen."; }
trap 'on_error $LINENO' ERR

pick_storage() {
  # erster Speicher, der Container-Volumes (rootdir) aufnehmen kann
  pvesm status --content rootdir 2>/dev/null | awk 'NR>1 && $3=="active"{print $1; exit}'
}

main() {
  [ "$(id -u)" -eq 0 ] || { err "Bitte als root ausführen."; exit 1; }
  command -v pct >/dev/null || { err "Dies ist kein Proxmox-Host (pct fehlt)."; exit 1; }
  [ -z "$RESTORE_FILE" ] || [ -f "$RESTORE_FILE" ] || { err "Sicherungsdatei nicht gefunden: $RESTORE_FILE"; exit 1; }

  STORAGE="${STORAGE:-$(pick_storage)}"
  [ -n "$STORAGE" ] || { err "Kein Speicher für Container gefunden (STORAGE=... setzen)."; exit 1; }

  msg "Suche Debian-Vorlage ..."
  pveam update >/dev/null 2>&1 || true
  TEMPLATE="$(pveam available --section system | awk '{print $2}' | grep -E '^debian-12-standard_.*_amd64' | sort -V | tail -n1)"
  [ -n "$TEMPLATE" ] || TEMPLATE="$(pveam available --section system | awk '{print $2}' | grep -E '^debian-1[3-9]-standard_.*_amd64' | sort -V | tail -n1)"
  [ -n "$TEMPLATE" ] || { err "Keine Debian-Vorlage gefunden."; exit 1; }
  TSTORE="$(pvesm status --content vztmpl | awk 'NR>1{print $1; exit}')"
  TSTORE="${TSTORE:-local}"
  pveam list "$TSTORE" | grep -q "$TEMPLATE" || { msg "Lade $TEMPLATE ..."; pveam download "$TSTORE" "$TEMPLATE"; }

  NET="name=eth0,bridge=$BRIDGE,ip=$IP"
  [ "$IP" != "dhcp" ] && [ -n "$GW" ] && NET="$NET,gw=$GW"
  [ -n "$VLAN" ] && NET="$NET,tag=$VLAN"

  msg "Erstelle Container $CTID ($CT_HOSTNAME) auf $STORAGE ..."
  pct create "$CTID" "$TSTORE:vztmpl/$TEMPLATE" \
    --hostname "$CT_HOSTNAME" --cores "$CORES" --memory "$MEMORY" --swap "$SWAP" \
    --rootfs "$STORAGE:$DISK" --net0 "$NET" \
    --onboot 1 --unprivileged 1 --features nesting=1 --ostype debian
  pct start "$CTID"

  msg "Warte auf Netzwerk ..."
  for _ in $(seq 1 60); do
    pct exec "$CTID" -- getent hosts github.com >/dev/null 2>&1 && break
    sleep 2
  done
  pct exec "$CTID" -- getent hosts github.com >/dev/null 2>&1 || { err "Container hat kein Netzwerk/DNS."; exit 1; }

  ENVS="REPO=$REPO BRANCH=$BRANCH TRUSTED_PROXY=$TRUSTED_PROXY"
  if [ -n "$RESTORE_FILE" ]; then
    pct push "$CTID" "$RESTORE_FILE" /root/restore-backup.tar.gz
    ENVS="$ENVS RESTORE_FILE=/root/restore-backup.tar.gz"
  fi
  msg "Richte osTicket im Container ein (dauert einige Minuten) ..."
  pct exec "$CTID" -- bash -c "apt-get update -qq && apt-get install -y -qq curl ca-certificates >/dev/null && \
    curl -fsSL https://raw.githubusercontent.com/$REPO/$BRANCH/scripts/setup.sh | $ENVS bash"

  CTIP="$(pct exec "$CTID" -- hostname -I | awk '{print $1}')"
  msg "Fertig! Agentenbereich: http://$CTIP/scp/"
  [ -n "$RESTORE_FILE" ] || msg "Zugangsdaten:  pct exec $CTID -- cat /root/osticket-zugang.txt"
}
main "$@"
