#!/bin/bash
set -euo pipefail
NODE_IP="$1"

# The private-network interface is the one that holds NODE_IP (e.g. enp0s8).
IFACE=$(ip -br -4 addr | grep -F "$NODE_IP/" | awk '{print $1}' || true)
if [ -z "$IFACE" ]; then
  echo "No interface has $NODE_IP" >&2
  exit 1
fi

# K3s in server (controller) mode, bound to the private network.
# K3S_TOKEN comes from the Vagrantfile env. The installer also puts kubectl in /usr/local/bin.
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="server \
  --node-ip=$NODE_IP \
  --flannel-iface=$IFACE \
  --write-kubeconfig-mode=644" sh -
