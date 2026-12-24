# 2. Deploy Slurm

Use the [Launchpad-Labs repository](https://github.com/elajoie/Launchpad-Labs). Lab 3 lives in its `lab3-slurm` folder: the blueprint in two versions, and the job scripts you run in chapters 3 and 4.

## Prepare the namespace

`slurmd` pods are privileged. Create the namespace yourself and label it so Kubernetes Pod Security admits them:

```bash
kubectl create namespace slurm
kubectl label namespace slurm pod-security.kubernetes.io/enforce=privileged
kubectl get namespace slurm --show-labels
```

The label only matters if the cluster enforces Pod Security Standards; on clusters that don't, it is harmless.

## Get the lab files

```bash
command -v git >/dev/null || sudo zypper --non-interactive install git-core
[ -d ~/launchpad-labs ] || git clone https://github.com/elajoie/Launchpad-Labs.git ~/launchpad-labs
git -C ~/launchpad-labs pull --ff-only
git -C ~/launchpad-labs rev-parse --short HEAD
cp -r ~/launchpad-labs/lab3-slurm ~/lab3      # your working copy
cd ~/lab3 && ls blueprints jobs
```

## Review the blueprint

Open `blueprints/slurm-gpu-1.0.0.yaml`. It has two components, both from SUSE Application Collection (`chartRepo: application-collection`):

| Component | Namespace | Key settings |
| --- | --- | --- |
| `slurm-operator` 1.3.0 | `slinky` | `crds.enabled: true`: the CRDs ship as a subchart that is off by default. `certManager.enabled: true`: the webhook certificate comes from cert-manager |
| `slurm` 1.3.0 | `slurm` | `dependsOn: slurm-operator`, so the CRDs and the validating webhook exist before the chart creates Slurm resources |

The `slurm` values define the cluster:

- **`controller`**: state on `nfs-client`, and `GresTypes: gpu` so Slurm tracks GPUs.
- **`nodesets.l40s`**: 2 replicas; each `slurmd` container is limited to 1 GPU, 6 CPUs and 24 GiB, which Slurm reads as the node's size; `Gres: gpu:1`; a partition named `l40s`, the default; `oversubscribeNode: true` for the single server.
- **`loginsets.lab`**: one login pod with a `ClusterIP` Service. The chart's default is a `LoadBalancer`, which LaunchPad doesn't provide.
- **`extraObjects`**: the `slurm-shared` claim (100 Gi, `ReadWriteMany`), mounted at `/shared` in the login and `slurmd` pods.

Images and their tags come from the chart: Slurm 26.05.6 on SUSE BCI 15.7.

## Install the blueprint

`Blueprint` is a cluster-scoped resource on the Rancher cluster. On LaunchPad that is the same cluster as the workload.

```bash
cd ~/lab3
kubectl apply -f blueprints/slurm-gpu-1.0.0.yaml
kubectl get blueprints.ai-factory.suse.com | grep slurm
```

**SUSE AI Factory › Blueprints** now lists **Slurm on Kubernetes (2 GPU) 1.0.0** with source **Custom** and two components.

1. Open **SUSE AI Factory › Blueprints › Slurm on Kubernetes (2 GPU)** and click **Install**.
2. **Target cluster:** the LaunchPad cluster. **Namespace:** `slurm`. The operator still goes to `slinky`, because per-component `targetNamespace` wins.
3. Keep the default configuration and click **Install**.

The operator creates an `AIWorkload` and two Fleet bundles, deployed in order: **operator → cluster**. Watch them come up:

```bash
kubectl -n slinky get pods                                  # 1. operator and webhook
kubectl get crd | grep slinky.slurm.net                     #    its CRDs
kubectl -n slurm get controllers,nodesets,loginsets,restapis # 2. the Slurm resources
kubectl -n slurm get pods -w                                 #    and their pods
```

The first start pulls the Slurm images, about a minute or two. Expected pods once ready:

```
slurm-controller-0          Running
slurm-login-lab-xxxxx       Running
slurm-restapi-xxxxx         Running
slurm-worker-l40s-0         Running
slurm-worker-l40s-1         Running
```

The `slurmd` pods each hold one GPU:

```bash
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd \
  -o custom-columns=POD:.metadata.name,GPU:.spec.containers[*].resources.limits.nvidia\\.com/gpu,NODE:.spec.nodeName
```

If a pod shows `ImagePullBackOff`, see the first rows of the table in [Clean up](06-clean-up.md).

## Log in

Run Slurm commands from the login pod. Keep its name in a variable for the rest of the lab:

```bash
LOGIN=$(kubectl -n slurm get pods -o name | grep slurm-login | head -1); echo $LOGIN
kubectl -n slurm exec -it $LOGIN -- bash
```

Inside the login pod:

```bash
sinfo
```

```
PARTITION AVAIL  TIMELIMIT  NODES  STATE NODELIST
l40s*        up   infinite      2   idle l40s-[0-1]
```

The `*` marks the default partition. Type `exit` to leave the login pod.

**Checkpoint:** the workload shows **Active** on **SUSE AI Factory › Workloads**, and `sinfo` shows two idle nodes in partition `l40s`. Continue to [First jobs](03-first-jobs.md).
