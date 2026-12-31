#!/bin/bash
# Installs what Part 3 needs on a Debian or Ubuntu VM: Docker, kubectl and k3d.
# Run it as your normal user (it uses sudo). Safe to run again: it skips what is already there.
set -euo pipefail

readonly KUBECTL_VERSION="v1.35.5" # same version as the K3s that this k3d release runs
readonly K3D_VERSION="v5.9.0"
ARCH="$(dpkg --print-architecture)" # amd64 or arm64, the names kubectl and k3d use too
readonly ARCH

is_installed() {
  command -v "$1" >/dev/null && echo "$1 is already installed"
}

# Docker's own apt repository: https://docs.docker.com/engine/install/ubuntu/
install_docker() {
  is_installed docker && return

  local distro codename
  distro="$(. /etc/os-release && echo "$ID")"
  codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"

  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL "https://download.docker.com/linux/$distro/gpg" -o /etc/apt/keyrings/docker.asc
  echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$distro $codename stable" |
    sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
  sudo apt-get update
  sudo apt-get install -y docker-ce docker-ce-cli containerd.io
}

# install_binary <name> <url>
install_binary() {
  is_installed "$1" && return

  local download
  download="$(mktemp)"
  curl -fL "$2" -o "$download"
  sudo install -m 0755 "$download" "/usr/local/bin/$1"
  rm "$download"
}

sudo apt-get update
sudo apt-get install -y ca-certificates curl git

install_docker
sudo systemctl enable --now docker
sudo usermod -aG docker "$(id -un)" # use docker without sudo

install_binary kubectl "https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/$ARCH/kubectl"
install_binary k3d "https://github.com/k3d-io/k3d/releases/download/$K3D_VERSION/k3d-linux-$ARCH"

docker --version
kubectl version --client
k3d version
echo "Done. Next: $(dirname "$0")/setup.sh"
