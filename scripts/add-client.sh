#!/usr/bin/env bash
# add-client.sh - add a new client peer.
# Usage: sudo ./add-client.sh <name>
# Generates the client's keypair and a ready-to-import config, then appends the
# peer to the running server (no server restart needed).
set -euo pipefail

NAME="${1:?usage: add-client.sh <client-name>}"
case "$NAME" in
  *[!A-Za-z0-9_-]*|"") echo "Invalid client name: $NAME" >&2; exit 1 ;;
esac
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(dirname "$SCRIPT_DIR")"
KEY_DIR="$PROJ_DIR/keys"
SERVER_PUB="$(cat "$KEY_DIR/server.pub")"
mkdir -p "$KEY_DIR" "$PROJ_DIR/clients"

# Pick the lowest free host address in 10.8.0.0/24, starting at .2.
# Used addresses come from existing client configs and the live peer list,
# so an address already assigned to a client is never handed out again.
USED=" $(grep -rhoE '10\.8\.0\.[0-9]+' "$PROJ_DIR/clients" /etc/wireguard/wg0.conf 2>/dev/null | sort -u | tr '\n' ' ') "
NEXT_IP=2
while case "$USED" in *" 10.8.0.$NEXT_IP "*) true ;; *) false ;; esac; do
  NEXT_IP=$((NEXT_IP + 1))
  if [ "$NEXT_IP" -gt 254 ]; then echo "No free addresses in 10.8.0.0/24" >&2; exit 1; fi
done
CLIENT_IP="10.8.0.${NEXT_IP}"

umask 077
wg genkey > "$KEY_DIR/client-$NAME.key"
wg pubkey < "$KEY_DIR/client-$NAME.key" > "$KEY_DIR/client-$NAME.pub"
CLIENT_PRIV="$(cat "$KEY_DIR/client-$NAME.key")"
CLIENT_PUB="$(cat "$KEY_DIR/client-$NAME.pub")"

# Client config (full tunnel; SERVER_ENDPOINT must be set to your public IP/DNS)
cat > "$PROJ_DIR/clients/$NAME.conf" <<EOF
[Interface]
PrivateKey = $CLIENT_PRIV
Address = $CLIENT_IP/32
DNS = 10.8.0.1

[Peer]
PublicKey = $SERVER_PUB
Endpoint = ${SERVER_ENDPOINT:-vpn.example.com}:51820
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
EOF

# Add peer to the live server and persist it in the config
wg set wg0 peer "$CLIENT_PUB" allowed-ips "$CLIENT_IP/32"
cat >> /etc/wireguard/wg0.conf <<EOF

[Peer]
# $NAME
PublicKey = $CLIENT_PUB
AllowedIPs = $CLIENT_IP/32
EOF

echo "Client '$NAME' ready: $CLIENT_IP - import clients/$NAME.conf on the device."
echo "Set SERVER_ENDPOINT env var to the server's public IP/DNS before adding real clients."
