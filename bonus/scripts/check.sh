#!/bin/bash
set -euo pipefail

host=gitlab.gitlab.svc.cluster.local
url="http://$host:8081"
repo="$url/root/mbentahi-playground.git"
export NO_PROXY="${NO_PROXY:-},$host,localhost,127.0.0.1"
export no_proxy="$NO_PROXY" GIT_TERMINAL_PROMPT=0
k() { kubectl --context k3d-iot "$@"; }
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*" >&2; exit 1; }

k -n gitlab wait --for=condition=Ready pod -l app=gitlab --timeout=120s >/dev/null ||
  fail "GitLab pod readiness"
pass "GitLab ready in gitlab"
token=$(k -n gitlab get secret gitlab-api -o jsonpath='{.data.token}' | base64 -d) ||
  fail "GitLab API secret"
version=$(printf 'PRIVATE-TOKEN: %s\n' "$token" |
  curl -fsS --max-time 20 -H @- "$url/api/v4/version") || fail "GitLab API (rerun setup if token expired)"
unset token
[[ $version =~ '"version"'[[:space:]]*:[[:space:]]*'"19.7.0"' ]] || fail "Expected GitLab 19.7.0"
pass "GitLab CE 19.7.0"
curl -kfsS --max-time 10 https://localhost:8080/ >/dev/null || fail "Argo CD dashboard"
pass "Argo CD on 8080"

head=$(git ls-remote --exit-code "$repo" refs/heads/main | cut -f1) || fail "GitLab main branch"
expected=$(curl -fsS --max-time 15 "$url/root/mbentahi-playground/-/raw/$head/deployment.yaml" |
  sed -n 's/.*image: wil42\/playground:\(v[12]\).*/\1/p') || fail "Read GitLab deployment"
[[ $expected == v1 || $expected == v2 ]] || fail "Unknown Playground tag"
pass "GitLab main $head requests $expected"

# A previous GitHub sync can still show Healthy immediately after switching sources.
deadline=$((SECONDS + 600))
while (( SECONDS < deadline )); do
  state=$(k -n argocd get application wil-playground -o jsonpath='{.spec.source.repoURL} {.status.sync.revision} {.status.sync.status} {.status.health.status}') ||
    fail "Read Argo CD Application"
  if [[ $state == "$repo $head Synced Healthy" ]] &&
     body=$(curl -fsS --max-time 5 http://localhost:8888/) &&
     [[ $body =~ '"status"'[[:space:]]*:[[:space:]]*'"ok"' &&
        $body =~ '"message"'[[:space:]]*:[[:space:]]*\"$expected\" ]]; then
    pass "Argo CD synced and healthy at GitLab commit $head"
    pass "Playground $expected on 8888"
    exit 0
  fi
  sleep 5
done
fail "Expected $head and $expected on 8888, last Application state: $state"
