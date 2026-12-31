# Local GitLab for Part 3

The bonus keeps the `iot` cluster, the `wil-playground` Application and the `dev` workload. GitLab becomes the source of the two manifests. Docker Hub still supplies the Playground image.

```mermaid
flowchart LR
  user[Git client on VM] -->|push main| git
  subgraph iot
    git[gitlab / GitLab CE]
    argo[argocd / Argo CD] -->|read every 30 seconds| git
    argo -->|reconcile| app[dev / Playground]
  end
```

## Run from the repository root

Use an AMD64 Debian or Ubuntu VM with 4 CPUs, at least 8 GB RAM (prefer 16 GB) and 40 GB disk. The VM needs access to GitHub and the image registries. Use a normal user with sudo. Install Git and OpenSSL if missing.

```bash
./p3/scripts/install.sh
# Log out and back in to activate the docker group.
./bonus/scripts/setup.sh
./bonus/scripts/check.sh
```

Setup creates `iot` with three ports or adds 8081 to P3's existing load balancer. It calls P3 setup if the Application is missing. This first bootstrap needs a working P3 GitHub source. Leave the VM's ports 8080, 8081 and 8888 available for this cluster. The VM's active kubectl context becomes `k3d-iot`.

| VM address | Purpose |
| --- | --- |
| http://gitlab.gitlab.svc.cluster.local:8081 | GitLab, sign in as root |
| https://localhost:8080 | Argo CD with its self-signed certificate |
| http://localhost:8888 | Playground |

Setup adds a loopback alias to the VM's /etc/hosts if absent. Kubernetes DNS resolves that same name to the gitlab Service in the gitlab namespace. This keeps the advertised clone URL usable from both locations. Use this HTTP configuration only in an isolated lab.

The single official CE container bundles GitLab's dependencies. This saves setup on one VM at the cost of a single point of failure. Recreate avoids concurrent writers to the two local volumes. Configuration and application data survive Pod replacement. Container logs are disposable. Check the [official releases](https://docs.gitlab.com/releases/) before evaluation. The manifest and version check currently pin 19.7.0.

## Demonstrate a rollout

Run these from the submission root. Use a separate checkout so pushes only reach local GitLab. Setup seeds an empty repository once. It reuses the API token until expiry (next UTC day). Rerun setup to renew it. The helper below reads it from the Kubernetes Secret for each push.

```bash
submission=$PWD
git clone http://gitlab.gitlab.svc.cluster.local:8081/root/mbentahi-playground.git ../mbentahi-playground
cd ../mbentahi-playground
git config --local user.name mbentahi
git config --local user.email mbentahi@localhost
push_lab() {
  git -c credential.helper= -c 'credential.helper=!f() {
    if [ "$1" = get ]; then
      echo username=oauth2
      printf "password="
      kubectl --context k3d-iot -n gitlab get secret gitlab-api -o jsonpath="{.data.token}" | base64 -d
      echo
    fi
  }; f' push origin main
}
sed -i 's/playground:v1/playground:v2/' deployment.yaml
git commit -m "Deploy v2" -- deployment.yaml
push_lab
"$submission/bonus/scripts/check.sh"
"$submission/bonus/scripts/setup.sh"  # should still report v2
git revert --no-edit HEAD
push_lab
"$submission/bonus/scripts/check.sh"
cd "$submission"
```

Check compares the GitLab main commit with Argo CD's synced revision and the live response with the requested version. Expect v1, then v2, then v1. Verify the submission repository's GitHub history is unchanged.

## Recovery exercises

Use the VM's k3d-iot context. These exercises temporarily change the running lab.

- Scale the deployment with `kubectl -n dev scale deployment wil-playground --replicas=3`. Watch `kubectl -n dev get deployment wil-playground -w` until self-healing restores one replica.
- Record the GitLab commit printed by check.sh. Replace the Pod with `kubectl -n gitlab delete pod -l app=gitlab`. Wait for `kubectl -n gitlab rollout status deployment/gitlab --timeout=30m`, then rerun check.sh and compare the commit.
- To sign in, read the generated password privately with `kubectl -n gitlab get secret gitlab-root -o jsonpath='{.data.password}' | base64 -d`. Never commit or share the output. The initial password only applies on first boot.
- To restore GitHub, run `./p3/scripts/setup.sh`. To resume local GitLab, run `./bonus/scripts/setup.sh`. Neither operation deletes GitLab.
- For a fresh start, back up GitLab first. Deleting the shared iot cluster destroys P3 and local storage. Only after deciding to discard them, follow P3's start-over instructions and rerun bonus setup.
