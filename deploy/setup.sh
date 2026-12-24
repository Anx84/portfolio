#!/bin/bash
# Run on the Proxmox host as root. Creates a small Debian container that serves
# the site and connects it to a Cloudflare Tunnel. It changes no other container.
#   bash setup.sh                  create everything
#   bash setup.sh tunnel <CTID>    only add or replace the tunnel token
set -euo pipefail
RAW=https://raw.githubusercontent.com/Anx84/portfolio/main/deploy/container.sh
NAME=portfolio

die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run this as root"
command -v pct >/dev/null || die "run this on the Proxmox host"

ask_token() {
  echo
  echo "Paste the Cloudflare tunnel token, or the whole install command that contains it."
  echo "Nothing is shown while you paste. Press Enter alone to skip."
  read -rs LINE; echo
  TOKEN=$(grep -oE 'eyJ[A-Za-z0-9+/=_-]+' <<<"$LINE" | tail -1 || true)
  [ -z "$LINE" ] || [ -n "$TOKEN" ] || die "that does not contain a tunnel token (it starts with eyJ)"
}
install_tunnel() { # CTID; the token goes in through stdin
  printf '%s' "$TOKEN" | pct exec "$1" -- bash -c '
    T=$(cat); cloudflared service uninstall >/dev/null 2>&1 || true
    cloudflared service install "$T"; sleep 5; systemctl is-active cloudflared'
}

if [ "${1:-}" = tunnel ]; then
  CT=${2:?usage: setup.sh tunnel CTID}
  [ "$(pct config "$CT" | awk '/^hostname:/{print $2}')" = "$NAME" ] || die "container $CT is not '$NAME'"
  ask_token; [ -n "$TOKEN" ] || die "no token given"
  install_tunnel "$CT"; echo "Tunnel connected."; exit
fi

! grep -qx "$NAME" <<<"$(pct list | awk '{print $NF}')" || die "a container named '$NAME' already exists"
ask_token

ROOT=$(pvesm status --content rootdir | awk 'NR>1 && $3=="active"{print $6, $1}' | sort -rn | awk 'NR==1{print $2}')
TMPL=$(pvesm status --content vztmpl | awk 'NR>1 && $3=="active"&&!n++{print $1}')
[ -n "$ROOT" ] || die "no storage accepts containers"
[ -n "$TMPL" ] || die "no storage accepts container templates"
pveam update >/dev/null
T=$(pveam available --section system | awk '{print $2}' | grep -E '^debian-1[23]-standard_.*amd64' | sort -V | tail -1)
[ -n "$T" ] || die "no Debian template found"
grep -q "$T" <<<"$(pveam list "$TMPL")" || pveam download "$TMPL" "$T"

CT=$(pvesh get /cluster/nextid | tr -d '"')
echo "Creating container $CT on $ROOT from $T"
pct create "$CT" "$TMPL:vztmpl/$T" --hostname "$NAME" --unprivileged 1 --features nesting=1 \
  --cores 1 --memory 256 --swap 256 --rootfs "$ROOT:4" \
  --net0 name=eth0,bridge=vmbr0,ip=dhcp --onboot 1 --description "Portfolio website, spacesicily.com"
pct start "$CT"

echo "Waiting for the network"
for i in $(seq 30); do
  pct exec "$CT" -- getent hosts deb.debian.org >/dev/null 2>&1 && break
  [ "$i" -lt 30 ] || die "container $CT has no internet access"
  sleep 2
done

F=$(mktemp); trap 'rm -f "$F"' EXIT
curl -fsSL "$RAW" -o "$F"
pct push "$CT" "$F" /root/container.sh
pct exec "$CT" -- bash /root/container.sh
[ -z "$TOKEN" ] || install_tunnel "$CT"

IP=$(pct exec "$CT" -- hostname -I | awk '{print $1}')
echo
echo "Done. Container $CT serves the site on your home network at http://$IP/"
[ -n "$TOKEN" ] && echo "The tunnel is connected." || echo "To add the tunnel later: bash $0 tunnel $CT"
