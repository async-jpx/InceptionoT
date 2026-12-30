#!/bin/bash
set -euo pipefail
NODE_IP="$1"
IFACE="$(ip -o -4 addr show | awk -v ip="$NODE_IP" '$4 ~ "^" ip "/" {print $2}')"
[ -n "$IFACE" ] || { echo "no interface has $NODE_IP" >&2; exit 1; }

# Wait for the server's API before joining.
until curl -sk "$K3S_URL/ping" >/dev/null; do echo "waiting for $K3S_URL"; sleep 5; done

# K3s in agent mode. K3S_URL and K3S_TOKEN come from the Vagrantfile env.
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="agent \
  --node-ip=$NODE_IP \
  --flannel-iface=$IFACE" sh -
