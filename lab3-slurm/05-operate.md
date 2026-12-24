# 5. Operate

Running Slurm on Kubernetes means two control loops work together: Slurm decides which jobs run on which nodes, and Kubernetes, through the Slinky operator, decides which nodes exist. This chapter exercises both, then upgrades the cluster through its blueprint.

Commands in this chapter run in the **System Console** or **in the login pod**; start each login shell with `source /shared/jobs/cluster.env`.

## Drain a node for maintenance

A Slurm administrator takes a node out of service by **draining** it: running jobs finish, but no new ones start there. The example drains `l40s-1`, the last of two workers; with one worker, drain `l40s-0` instead and every job waits until you resume it. In the login pod:

```bash
NODE=l40s-$((WORKERS - 1))
scontrol update nodename=$NODE state=drain reason="lab maintenance"
sinfo
```

```
PARTITION AVAIL  TIMELIMIT  NODES  STATE NODELIST
l40s*        up   infinite      1  drain l40s-1
l40s*        up   infinite      1   idle l40s-0
```

Submit one more one-GPU job than the cluster has GPUs outside the drained node. The extra one waits until the drained node returns:

```bash
FREE=$((TOTAL_GPUS - GPUS_PER_WORKER))
for i in $(seq 1 $((FREE + 1))); do sbatch --job-name=drain$i --gres=gpu:1 --output=/shared/jobs/logs/%x-%j.out --wrap "sleep 60"; done
squeue
scontrol update nodename=$NODE state=resume
squeue                                  # the waiting job starts on the resumed node
```

## Scale a NodeSet: give a GPU back to Kubernetes

The number of Slurm nodes is the NodeSet's replica count. Scale it down by one and the last `slurmd` pod goes away, releasing its GPUs to Kubernetes; with one worker, that is the whole GPU NodeSet. In the System Console:

```bash
source ~/lab3/jobs/cluster.env
kubectl -n slurm get nodesets
kubectl -n slurm scale nodeset slurm-worker-l40s --replicas=$((WORKERS - 1))
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd -w      # the last l40s pod terminates; Ctrl+C
kubectl describe node | grep -A8 'Allocated resources' | grep nvidia.com/gpu
```

Before the pod stops, the operator marks its Slurm node down and drains it, so Slurm stops sending it work. While jobs run on a node, a PodDisruptionBudget (`workloadDisruptionProtection`) keeps Kubernetes from evicting it. In the login pod, `sinfo` now shows that node as down: Slurm keeps the record, and the node returns when the pod does.

Scale back up:

```bash
kubectl -n slurm scale nodeset slurm-worker-l40s --replicas=$WORKERS
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd -w      # Ctrl+C when all are Running
```

In the login pod, `sinfo` shows every node `idle` again. If a node stays drained with reason `slurm-operator: Pod is terminating`, resume it with `scontrol update nodename=l40s-<N> state=resume`.

The blueprint still says `$WORKERS` replicas, and a later change to the workload sets that number again. For a lasting change, publish a new blueprint version, as you do below. With an autoscaler such as KEDA, the operator can also scale NodeSets from the length of the Slurm queue.

## Use the Slurm REST API

`slurmrestd` exposes Slurm over HTTP, for portals, pipelines and schedulers that submit work programmatically. It authenticates each request with a JSON Web Token that `scontrol token` issues for the calling user, sent in the `X-SLURM-USER-TOKEN` header. The commands below pass the token only to the REST client: with `SLURM_JWT` exported in the shell, `srun` and `sbatch` try to use it and fail with `auth/jwt is not supported`.

The login image has no `curl`, so the lab uses `slurm_rest.py`, a short Python client that needs only the standard library: each command is one HTTP call, which you can read in the script. In the login pod:

```bash
TOKEN=$(scontrol token lifespan=900)           # SLURM_JWT=…, valid for 15 minutes
R() { env "$TOKEN" python3 /shared/jobs/slurm_rest.py "$@"; }
R versions                                     # GET /openapi/v3: the API versions on offer
R ping                                         # GET /slurm/v0.0.45/ping/
R nodes                                        # GET /slurm/v0.0.45/nodes/
```

```
v0.0.45
slurm-controller-0 latency=958 primary=True responding=True status=No error
l40s-0 IDLE,DYNAMIC_NORM
l40s-1 IDLE,DYNAMIC_NORM
```

`DYNAMIC_NORM` marks a dynamic node: the slurmd pod registered itself when it started, instead of being listed in `slurm.conf`. Submit a job over the API, one task on each node; `$WORKERS` comes from `cluster.env`, so the job never asks for more nodes than exist. The script sends `POST /slurm/v0.0.45/job/submit` with a JSON body: the partition, working directory, output file, node and task counts, and the batch script itself.

```bash
R submit $WORKERS
squeue
cat /shared/jobs/logs/rest-hello-*.out
```

The token is all it takes to submit jobs as that user, so treat it like a password. Production clusters connect the login pods to an identity provider through SSSD, so tokens belong to real users rather than `root`.

## Upgrade the blueprint: add a CPU partition

Pre- and post-processing don't need a GPU, but on this cluster every job takes a GPU node. Version 1.1.0 of the blueprint adds a second NodeSet, `cpu`: two Slurm nodes with 2 CPUs and 4 GiB each and no GPU, in a partition `cpu` that jobs must ask for. The GPU NodeSet is unchanged. Compare the versions:

```bash
cd ~/lab3
diff blueprints/slurm-gpu-1.0.0.yaml blueprints/slurm-gpu-1.1.0.yaml
kubectl apply -f blueprints/slurm-gpu-1.1.0.yaml
kubectl get blueprints.ai-factory.suse.com | grep slurm
```

Blueprints are immutable per version, so 1.1.0 is a new Blueprint next to 1.0.0. Upgrade the running workload in **SUSE AI Factory › Workloads**: select the Slurm workload and upgrade it to **1.1.0**. Or from the System Console:

```bash
kubectl get aiworkloads.ai-factory.suse.com -A \
  -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,BLUEPRINT:.spec.source.blueprint.name,VERSION:.spec.source.blueprint.version
export WL_NS=<namespace> WL=<name>      # the slurm-gpu row
kubectl -n $WL_NS patch aiworkloads.ai-factory.suse.com $WL --type merge \
  -p '{"spec":{"source":{"blueprint":{"version":"1.1.0"}}}}'
kubectl -n slurm get nodesets
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd -w      # cpu-0 and cpu-1 appear; Ctrl+C
```

In the login pod:

```bash
sinfo
srun --partition=cpu --nodes=2 bash -c 'echo $HOSTNAME'
srun --partition=cpu /shared/venv/bin/python -c 'import torch; print("CUDA available:", torch.cuda.is_available())'
```

```
PARTITION AVAIL  TIMELIMIT  NODES  STATE NODELIST
l40s*        up   infinite      2   idle l40s-[0-1]
cpu          up   infinite      2   idle cpu-[0-1]
```

The `l40s` line follows your cluster size; the `cpu` NodeSet always has two nodes.

The CPU nodes share `/shared`, so they run the same Python environment, without a GPU. GPU jobs that were running during the upgrade keep running, because the `l40s` NodeSet did not change.

**Checkpoint:** you drained and resumed a node, scaled the GPU NodeSet down and back to `$WORKERS`, submitted a job through the REST API, and `sinfo` shows partitions `l40s` and `cpu`. Continue to [Clean up](06-clean-up.md).
