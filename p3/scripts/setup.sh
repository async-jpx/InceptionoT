#!/bin/bash
# Creates the K3d cluster, installs Argo CD in it, and hands the app over to Argo CD.
# Safe to run again: it reuses the cluster and re-applies the same configuration.
set -euo pipefail

SCRIPT="$(readlink -f "$0")"
CONFS_DIR="$(dirname "$SCRIPT")/../confs"
readonly SCRIPT CONFS_DIR
readonly CLUSTER="iot"
readonly APP="wil-playground"
readonly APP_URL="http://localhost:8888/"
readonly READY_TIMEOUT="600s"

# install.sh adds you to the docker group, but a shell opened before that doesn't know it yet.
# In that case, run this script again through "sg", which starts it with the new group.
ensure_docker_access() {
  docker info >/dev/null 2>&1 && return
  if id -nG | grep -qw docker; then
    echo "Docker isn't answering. Check it with: sudo systemctl status docker" >&2
    exit 1
  fi
  exec sg docker -c "bash '$SCRIPT'"
}

create_cluster() {
  if k3d cluster get "$CLUSTER" >/dev/null 2>&1; then
    k3d cluster start "$CLUSTER"
  else
    k3d cluster create --config "$CONFS_DIR/k3d.yaml"
  fi
  k3d kubeconfig merge "$CLUSTER" --kubeconfig-merge-default --kubeconfig-switch-context >/dev/null
  kubectl wait --for=condition=Ready node --all --timeout="$READY_TIMEOUT"
}

install_argocd() {
  kubectl apply -f "$CONFS_DIR/namespaces.yaml"
  # Server-side apply, because one of Argo CD's CRDs is too big for a normal apply.
  kubectl apply --server-side --force-conflicts -k "$CONFS_DIR/argocd"
  kubectl -n argocd rollout status statefulset,deployment --timeout="$READY_TIMEOUT"
}

deploy_app() {
  kubectl apply -f "$CONFS_DIR/application.yaml"
  if ! kubectl -n argocd wait "application/$APP" --timeout="$READY_TIMEOUT" \
    --for=jsonpath='{.status.sync.status}'=Synced ||
    ! kubectl -n argocd wait "application/$APP" --timeout="$READY_TIMEOUT" \
      --for=jsonpath='{.status.health.status}'=Healthy; then
    echo "Argo CD could not deploy $APP:" >&2
    kubectl -n argocd get application "$APP" -o jsonpath='{.status.conditions[*].message}{"\n"}' >&2
    exit 1
  fi
}

verify_app() {
  local response
  if ! response="$(curl -fsS --retry 10 --retry-all-errors --retry-max-time 60 --max-time 5 "$APP_URL")"; then
    echo "Could not reach the application at $APP_URL" >&2
    return 1
  fi
  if ! [[ $response =~ '"status"'[[:space:]]*:[[:space:]]*'"ok"' &&
          $response =~ '"message"'[[:space:]]*:[[:space:]]*'"v'[12]'"' ]]; then
    echo "Unexpected playground response from $APP_URL: $response" >&2
    return 1
  fi
  echo "App:     $APP_URL -> $response"
}

print_summary() {
  local password
  password="$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
  kubectl get pods -n dev
  echo "Argo CD: https://localhost:8080 (user: admin, password: $password)"
}

ensure_docker_access
create_cluster
install_argocd
deploy_app
verify_app
print_summary
