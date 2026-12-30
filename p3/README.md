# Part 3: K3d and Argo CD

You push to GitHub, and Argo CD makes the cluster match what you pushed.

```mermaid
flowchart LR
    you([You]) -- "git push (v1 → v2)" --> repo[("GitHub<br/>p3/confs/app")]
    subgraph vm [Your VM]
        subgraph docker [Docker]
            subgraph k3d [K3d cluster: iot]
                argocd["namespace argocd<br/>Argo CD"]
                dev["namespace dev<br/>wil-playground"]
            end
        end
    end
    repo -- "checked every 30 s" --> argocd
    argocd -- "applies the change" --> dev
    hub[("Docker Hub<br/>wil42/playground")] -- "image v1 or v2" --> dev
    you -- "curl localhost:8888" --> dev
```

## K3s and K3d

```mermaid
flowchart TB
    subgraph p1 [Parts 1 and 2: K3s]
        vm1["VM = K3s node"]
        vm2["VM = K3s node"]
    end
    subgraph p3 [Part 3: K3d]
        subgraph one [One VM with Docker]
            c1["container = K3s node"]
            c2["container = load balancer"]
        end
    end
```

| | K3s | K3d |
|---|---|---|
| What it is | A small Kubernetes | A tool that runs K3s inside Docker |
| A node is | A machine (here, a VM) | A Docker container |
| Needs | Linux | Docker |
| New cluster | Boot and set up a VM | One command, a few seconds |

K3d doesn't replace K3s: the cluster it creates **is** K3s.

## Run it

On a Debian or Ubuntu VM on an Intel/AMD machine, with about 4 GB of RAM, as your normal user:

```bash
./p3/scripts/install.sh   # Docker, kubectl, k3d
./p3/scripts/setup.sh     # cluster, Argo CD, app
```

Both can be run again safely. `setup.sh` ends by printing the app's answer and the Argo CD login.

```bash
kubectl get ns                # argocd and dev
kubectl get pods -n dev       # wil-playground, Running
curl http://localhost:8888/   # {"status":"ok", "message": "v1"}
```

Argo CD's page is at https://localhost:8080. The browser warns about the certificate, because Argo CD signs it itself.

## Change the version

On the branch that Argo CD follows (`main`):

```bash
sed -i 's/playground:v1/playground:v2/' p3/confs/app/deployment.yaml
git commit -am "v2" && git push
```

Argo CD sees the push within about 30 seconds. Then:

```bash
kubectl get application -n argocd -w   # OutOfSync, then Synced and Healthy (Ctrl+C to stop)
curl http://localhost:8888/            # {"status":"ok", "message": "v2"}
```

## What each file does

| File | Role |
|---|---|
| `scripts/install.sh` | Installs the tools |
| `scripts/setup.sh` | Creates everything in the cluster |
| `confs/k3d.yaml` | The cluster and its two open ports |
| `confs/namespaces.yaml` | `argocd` and `dev` |
| `confs/argocd/` | Argo CD's official install, checking Git every 30 s |
| `confs/application.yaml` | Tells Argo CD which repository and folder to follow |
| `confs/app/` | **The folder Argo CD follows**: the app itself |

To follow another repository, change `repoURL` in `confs/application.yaml`, push, and run `setup.sh` again.

## Start over

```bash
k3d cluster delete iot
```
