#!/bin/bash
set -euo pipefail
NODE_IP="$1"
IFACE="$(ip -o -4 addr show | awk -v ip="$NODE_IP" '$4 ~ "^" ip "/" {print $2}')"
[ -n "$IFACE" ] || { echo "no interface has $NODE_IP" >&2; exit 1; }

# K3s in server (controller) mode, bound to the private network.
# K3S_TOKEN comes from the Vagrantfile env. The installer also puts kubectl in /usr/local/bin.
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="server \
  --node-ip=$NODE_IP \
  --flannel-iface=$IFACE \
  --write-kubeconfig-mode=644" sh -
