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
rm -rf ~/lab3 && cp -r ~/launchpad-labs/lab3-slurm ~/lab3      # a fresh working copy
cd ~/lab3 && ls configure.sh blueprints jobs
```

The working copy is replaced each time: `cp -r` into an existing `~/lab3` would put the new files in `~/lab3/lab3-slurm` and leave the old ones in place. Copy any of your own changes out of `~/lab3` first.

## Size the cluster

`configure.sh` sets how many workers (Slurm nodes) the GPU NodeSet has and how many GPUs each one gets, and whether Slurm binds jobs to GPUs. It edits the lines marked `lab-size` and `lab-bind` in both blueprint versions and writes `jobs/cluster.env`, which the job scripts and the commands in later chapters read. Run it before you apply the blueprint:

```bash
cd ~/lab3
./configure.sh 2 1        # WORKERS GPUS_PER_WORKER
cat jobs/cluster.env
```

| Size | Command | Use it for |
| --- | --- | --- |
| 2 workers × 1 GPU | `./configure.sh 2 1` | The default: a two-node Slurm cluster, multi-node jobs. This guide's example output uses it |
| 1 worker × 1 GPU | `./configure.sh 1 1` | A single GPU, for example a quick test or when the other GPU is busy. Multi-node training and draining a node don't apply |
| 1 worker × 2 GPUs | `./configure.sh 1 2` | One Slurm node with both GPUs: multi-GPU training on one node, and two one-GPU jobs side by side |
| One worker per GPU server | `./configure.sh per-node` | Clusters of GPU VMs or bare-metal RKE2 servers: one Slurm node per server with all its GPUs, one pod per server. Reads the servers from `kubectl`; the smallest one sets the GPU count |

Each worker gets 6 CPUs and 24 GiB of memory per GPU; add two more arguments to change that, for example `./configure.sh 2 1 4 16`. On larger servers, give the real figures, minus what the node needs for itself. When `kubectl` works, the script refuses sizes the cluster can't schedule, and sets `oversubscribeNode` to `false` when every worker fits on its own GPU server, so the pods spread one per server. Run it again to change the size; it always rewrites the same lines.

GPU binding is on by default. `--no-bind`, for example `./configure.sh 2 1 --no-bind`, comments the `lab-bind` lines out: Slurm then only counts GPUs, and every job on a Slurm node sees all of that node's GPUs. Use it if the binding check below fails.

## Review the blueprint

Open `blueprints/slurm-gpu-1.0.0.yaml`. It has two components, both from SUSE Application Collection (`chartRepo: application-collection`):

| Component | Namespace | Key settings |
| --- | --- | --- |
| `slurm-operator` 1.3.0 | `slinky` | `crds.enabled: true`: the CRDs ship as a subchart that is off by default. `certManager.enabled: true`: the webhook certificate comes from cert-manager |
| `slurm` 1.3.0 | `slurm` | `dependsOn: slurm-operator`, so the CRDs and the validating webhook exist before the chart creates Slurm resources |

The `slurm` values define the cluster:

- **`controller`**: state on `nfs-client`, `GresTypes: gpu` so Slurm tracks GPUs, and `TaskPlugin: task/cgroup,task/affinity` to confine each job.
- **`configFiles`**: `gres.conf` with `AutoDetect=nvidia`, and `cgroup.conf` with `ConstrainDevices=yes` plus CPU and memory limits. With the `TaskPlugin` line these are the `lab-bind` lines.
- **`nodesets.l40s`**: `replicas` workers; each `slurmd` container is limited to its GPUs, CPUs and memory, which Slurm reads as the node's size, and `Gres` matches the GPU count. These are the `lab-size` lines; a partition named `l40s`, the default; `oversubscribeNode`, `true` when the pods share one server. The pods run only on nodes labeled `nvidia.com/gpu.present=true` by the GPU Operator, and tolerate the `nvidia.com/gpu` taint that GPU servers often carry.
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

**SUSE AI Factory › Blueprints** now lists **Slurm on Kubernetes (GPU) 1.0.0** with source **Custom** and two components.

1. Open **SUSE AI Factory › Blueprints › Slurm on Kubernetes (GPU)** and click **Install**.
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
slurm-worker-l40s-1         Running      # one slurm-worker-l40s-N per worker
```

Each `slurmd` pod holds its GPUs:

```bash
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd \
  -o custom-columns=POD:.metadata.name,GPU:.spec.containers[*].resources.limits.nvidia\\.com/gpu,NODE:.spec.nodeName
```

If a pod shows `ImagePullBackOff`, see the first rows of the table in [Clean up](06-clean-up.md).

### Check GPU binding

Binding assumes each `slurmd` pod sees only the GPUs Kubernetes gave it. The pods run privileged, and on some setups a privileged container sees every GPU of its server. Compare what each pod sees with its limit:

```bash
for p in $(kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd -o name | grep l40s); do
  echo "== $p limit $(kubectl -n slurm get $p -o jsonpath='{.spec.containers[?(@.name=="slurmd")].resources.limits.nvidia\.com/gpu}')"
  kubectl -n slurm exec $p -c slurmd -- nvidia-smi -L
done
```

Each pod should list as many GPUs as its limit, and no GPU should appear in two pods. If a pod lists more, Slurm would give jobs GPUs that belong to the other pod: rerun `configure.sh` with `per-node` (one pod per server) or `--no-bind`, publish the blueprint again and reinstall. With one pod per server, the check always passes.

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

The `*` marks the default partition. With one worker, `sinfo` shows `1 idle l40s-0`. Type `exit` to leave the login pod.

**Checkpoint:** the workload shows **Active** on **SUSE AI Factory › Workloads**, and `sinfo` shows one idle node per worker in partition `l40s`. Continue to [First jobs](03-first-jobs.md).
