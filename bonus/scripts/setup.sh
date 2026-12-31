#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."
host=gitlab.gitlab.svc.cluster.local
url="http://$host:8081"
project=mbentahi-playground
export NO_PROXY="${NO_PROXY:-},$host,localhost,127.0.0.1"
export no_proxy="$NO_PROXY"

if [[ $(uname -sm) != 'Linux x86_64' ]]; then
  echo "Use an AMD64 Linux VM for Playground." >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  echo "Check Docker access and log in again after running p3/scripts/install.sh." >&2
  exit 1
fi

if ! k3d cluster get iot >/dev/null 2>&1; then
  k3d cluster create --config bonus/confs/k3d.yaml
else
  k3d cluster start iot
  if ! docker port k3d-iot-serverlb 8081/tcp 2>/dev/null | grep -Fxq '127.0.0.1:8081'; then
    k3d cluster edit iot --port-add '127.0.0.1:8081:8081@loadbalancer'
  fi
fi
k3d kubeconfig merge iot --kubeconfig-merge-default --kubeconfig-switch-context >/dev/null
k() { kubectl --context k3d-iot "$@"; }
k wait node --all --for=condition=Ready --timeout=180s

# P3 resets the source to GitHub. Only bootstrap it when the Application is absent.
if ! k -n argocd get application wil-playground >/dev/null 2>&1; then
  ./p3/scripts/setup.sh
fi
if ! getent hosts "$host" >/dev/null; then
  printf '\n127.0.0.1 %s\n' "$host" | sudo tee -a /etc/hosts >/dev/null
fi
getent ahostsv4 "$host" | grep -q '^127\.0\.0\.1 ' || {
  echo "Check the VM hosts entry for $host" >&2
  exit 1
}

k create namespace gitlab --dry-run=client -o yaml | k apply -f -
root_secret=$(k -n gitlab get secret gitlab-root --ignore-not-found -o name)
if [[ -z $root_secret ]]; then
  openssl rand -hex 24 | tr -d '\n' |
    k -n gitlab create secret generic gitlab-root --from-file=password=/dev/stdin
fi
k apply -f bonus/confs/gitlab.yaml
k -n gitlab rollout status deployment/gitlab --timeout=30m
curl -fsS --retry 12 --retry-all-errors --max-time 10 --retry-max-time 120 "$url/users/sign_in" >/dev/null

# Keep the short-lived bootstrap token out of arguments, logs and Git remotes.
api() {
  printf 'PRIVATE-TOKEN: %s\n' "$token" | curl -sS --max-time 60 -H @- "$@"
}
token=$(k -n gitlab get secret gitlab-api --ignore-not-found -o jsonpath='{.data.token}' | base64 -d)
if [[ -z $token ]] || ! api -f "$url/api/v4/version" >/dev/null; then
  token="$(k -n gitlab exec deployment/gitlab -- gitlab-rails runner '
    user = User.find_by_username!("root")
    pat = user.personal_access_tokens.create!(name: "iot-bootstrap", scopes: [:api],
                                              expires_at: 1.day.from_now.to_date)
    puts pat.token
  ' | tail -n 1)"
  [[ -n $token ]]
  printf '%s' "$token" | k -n gitlab create secret generic gitlab-api --from-file=token=/dev/stdin \
    --dry-run=client -o yaml | k apply --server-side -f -
fi
status=$(api -o /dev/null -w '%{http_code}' "$url/api/v4/projects/root%2F$project")
case "$status" in
  404) api -f --data "name=$project&visibility=public&default_branch=main" "$url/api/v4/projects" >/dev/null ;;
  200) ;;
  *) echo "GitLab project lookup failed: HTTP $status" >&2; exit 1 ;;
esac

repo="$url/root/$project.git"
export GIT_TERMINAL_PROMPT=0
branches=$(git ls-remote --heads "$repo")
if [[ -z $branches ]]; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  git init -q -b main "$work"
  cp p3/confs/app/{deployment,service}.yaml "$work/"
  git -C "$work" add deployment.yaml service.yaml
  git -C "$work" -c user.name=mbentahi -c user.email=mbentahi@localhost commit -qm "Deploy Playground v1"
  # Git expands the token inside its helper so it never appears in argv.
  # shellcheck disable=SC2016
  GITLAB_TOKEN="$token" git -C "$work" -c credential.helper= \
    -c 'credential.helper=!f() { echo username=oauth2; echo "password=$GITLAB_TOKEN"; }; f' \
    push "$repo" main
fi
unset token
k apply -f bonus/confs/application.yaml
k -n argocd annotate application wil-playground argocd.argoproj.io/refresh=hard --overwrite
./bonus/scripts/check.sh
