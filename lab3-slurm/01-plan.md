# 1. Plan and verify

## How Slurm runs on Kubernetes

A Slurm cluster has a few daemons: `slurmctld`, the controller that queues and schedules jobs; `slurmd` on every compute node, which runs them; optionally `slurmrestd` for a REST API and `slurmdbd` for accounting; and login nodes where users run `srun`, `sbatch` and `squeue`.

Slinky's operator runs each of them as Kubernetes pods, described by custom resources that the `slurm` chart creates:

| Custom resource | Becomes | In this lab |
| --- | --- | --- |
| `Controller` | `slurmctld` StatefulSet with a small state volume | `slurm-controller-0` |
| `NodeSet` | A set of identical `slurmd` pods. Each pod is one Slurm node; its CPU, memory and GPU limits are what Slurm schedules | NodeSet `l40s`: Slurm nodes `l40s-0` and `l40s-1`, one L40S each |
| `LoginSet` | Login pods with the Slurm client tools (`sackd`, optional SSH) | `slurm-login-lab`, reached with `kubectl exec` |
| `RestApi` | `slurmrestd` Deployment and Service | `slurm-restapi:6820` |
| `Accounting` | `slurmdbd`, backed by MariaDB | Off in this lab |

Slurm nodes register themselves when their pod starts ("dynamic nodes"), so scaling a NodeSet adds or removes Slurm nodes without editing `slurm.conf`.

## What you will build

![The AI Factory blueprint installs the Slurm operator in namespace slinky, then the Slurm cluster in namespace slurm: login pod, slurmctld and slurmrestd, two Slurm nodes with one L40S each, and a shared volume](assets/slurm-architecture.png)

The blueprint installs the operator first, then the cluster. The operator turns the cluster's custom resources into pods. You submit work from the login pod, or through `slurmrestd`; `slurmctld` schedules it onto the two Slurm nodes, and every Slurm pod mounts the shared volume at `/shared`. The controller keeps its own small state volume, not shown.

**Two Slurm nodes, one GPU each.** The server is one Kubernetes node with two GPUs. Running two `slurmd` pods with one GPU each, instead of one pod with both, gives you a real two-node Slurm cluster: multi-node jobs, a rendezvous between nodes, and gradients averaged over the network. The blueprint sets `oversubscribeNode: true`, which lets both pods share one Kubernetes node. On a cluster of GPU servers, VMs or bare-metal RKE2, the usual layout is one Slurm node per server with all its GPUs, as Nebius Soperator does; chapter 2 sets that up with `./configure.sh per-node`.

**Other sizes.** Chapter 2 sizes the cluster with one command: the number of workers (Slurm nodes) and the GPUs each one gets. Two workers with one GPU each is the default and what this guide shows; one worker with one GPU runs the whole lab on a single GPU, without the multi-node parts.

**GPUs as GRES.** Slurm calls GPUs *generic resources* (GRES). Each `slurmd` pod asks Kubernetes for `nvidia.com/gpu: 1`, so the NVIDIA GPU Operator's device plugin gives it one L40S, and the NodeSet tells Slurm the node has `gpu:1`. Jobs then ask Slurm for GPUs with `--gres=gpu:1`.

**GPU binding.** Counting GPUs is not enough on a node with several: Slurm must also give each job its own. The blueprint turns this on, as Soperator and the Slinky documentation do: `gres.conf` has `AutoDetect=nvidia`, so `slurmd` finds each GPU through the NVIDIA driver, and `cgroup.conf` has `ConstrainDevices=yes` with the `task/cgroup` plugin, so a job can open only the GPUs Slurm allocated to it and sees them as `CUDA_VISIBLE_DEVICES`. Two one-GPU jobs on a two-GPU node then run on different GPUs.

**A shared file system.** HPC clusters share home and project directories across nodes. Every Slurm pod mounts the `slurm-shared` volume at `/shared`, which holds the job scripts, the Python environment, the model cache and the job output.

**Privileged compute pods.** `slurmd` runs privileged, with capabilities such as `SYS_ADMIN`, so it can manage the processes and cgroups of the jobs it runs. The `slurm` namespace must allow privileged pods.

## Check the platform

Open the System Console and run:

```bash
# 1. GPUs on the host: expect 2 x NVIDIA L40S
nvidia-smi -L

# 2. One Ready node with 2 allocatable GPUs, and nothing else holding them
kubectl get nodes -o custom-columns=NODE:.metadata.name,CPU:.status.allocatable.cpu,MEM:.status.allocatable.memory,GPU:.status.allocatable.nvidia\\.com/gpu
kubectl get pods -A -o json | jq -r '.items[] | select(.status.phase=="Running") | select(.spec.containers[].resources.limits["nvidia.com/gpu"]) | "\(.metadata.namespace)/\(.metadata.name)"' | sort -u

# 3. GPU Operator healthy
kubectl -n nvidia-gpu-operator get pods

# 4. cert-manager running: the Slurm operator's webhook certificate comes from it
kubectl -n cert-manager get pods

# 5. Storage class for the shared volume and the controller state
kubectl get storageclass nfs-client

# 6. SUSE AI Factory operator version: expect 2.5.0
kubectl -n aif-operator get deployments -L helm.sh/chart
```

The second command should list no pods: if Lab 1 or Lab 2 workloads still hold GPUs, delete them in **SUSE AI Factory › Workloads** first. Each worker needs 6 CPUs and 24 GiB of memory per GPU, so the default size needs 12 CPUs and 48 GiB, plus a little for the controller, login and REST pods.

## Give SUSE AI Factory your registry credentials

The blueprint's two charts and all Slurm images come from SUSE Application Collection (`dp.apps.rancher.io`). If you completed Lab 1 on this reservation, the operator already has your credentials; skip to the checkpoint. Otherwise follow **Give SUSE AI Factory your registry credentials** in [Lab 1, chapter 1](../lab1-token-factory/01-plan.md). For this lab only the `applicationCollection` entry is needed.

Your Application Collection account must include the **SUSE AI** subscription for Slurm Operator and **Prime** for Slurm Cluster. Check that both charts resolve with your credentials:

```bash
helm registry login dp.apps.rancher.io -u '<application-collection-user>'
helm show chart oci://dp.apps.rancher.io/charts/slurm-operator --version 1.3.0 | grep -E '^(name|version|appVersion)'
helm show chart oci://dp.apps.rancher.io/charts/slurm --version 1.3.0 | grep -E '^(name|version|appVersion)'
```

The operator passes the credentials to the workload's namespaces and adds them to their ServiceAccounts, so every Slurm pod can pull its image, including the pods the Slurm operator creates itself.

**Checkpoint:** two free L40S GPUs, cert-manager and `nfs-client` present, operator 2.5.0, and both charts resolve at version 1.3.0 (Slurm `26.05.6`). Continue to [Deploy Slurm](02-deploy.md).
