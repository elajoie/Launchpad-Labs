# 3. First jobs

Slurm users work from a login node: they look at the cluster with `sinfo`, run short interactive commands with `srun`, and submit batch scripts with `sbatch`. Slurm queues each job until the resources it asked for are free.

Commands in this chapter run either in the **System Console** or **in the login pod**. Open a shell in the login pod with:

```bash
LOGIN=$(kubectl -n slurm get pods -o name | grep slurm-login | head -1)
kubectl -n slurm exec -it $LOGIN -- bash
```

## Inspect the nodes

In the login pod:

```bash
sinfo -N -l
scontrol show node l40s-0 | grep -E 'NodeName|CPUTot|RealMemory|Gres|State'
scontrol show partition l40s | grep -E 'PartitionName|Nodes|Default|State'
```

Each Slurm node has the 6 CPUs and about 24 GiB of memory from its pod limits, and `Gres=gpu:1`. Slurm doesn't know these are pods; to Slurm they are two compute nodes.

## Run interactive commands

`srun` runs a command as a job step and waits for it. In the login pod:

```bash
srun hostname                                  # one task, on whichever node is free
srun --nodes=2 hostname                        # one task on each node
srun --gres=gpu:1 nvidia-smi -L                # one GPU
srun --nodes=2 --gres=gpu:1 nvidia-smi -L      # one GPU per node: two different UUIDs
```

The last command lists two different GPU UUIDs: each Slurm node sees only the GPU Kubernetes gave its pod.

## Copy the job scripts to the shared volume

Every Slurm node and the login pod mount `slurm-shared` at `/shared`. Copy the job scripts and Lab 2's training data there. In the System Console:

```bash
kubectl -n slurm exec $LOGIN -- mkdir -p /shared/jobs/data /shared/jobs/logs /shared/runs
for f in ~/lab3/jobs/*; do
  kubectl -n slurm exec -i $LOGIN -- sh -c "cat > /shared/jobs/$(basename $f)" < "$f"
done
for f in ~/launchpad-labs/lab2-runai/notebooks/data/*.jsonl; do
  kubectl -n slurm exec -i $LOGIN -- sh -c "cat > /shared/jobs/data/$(basename $f)" < "$f"
done
kubectl -n slurm exec $LOGIN -- ls -l /shared/jobs /shared/jobs/data
```

You see `env.sh`, `hello.sbatch`, `setup-env.sbatch`, `train-ddp.sbatch`, `train_lora_ddp.py`, and the two `triage-*.jsonl` files.

## Submit a batch job

A batch script is a shell script whose `#SBATCH` lines are the job's resource request. Look at `hello.sbatch`, then submit it. In the login pod:

```bash
cd /shared/jobs
cat hello.sbatch
sbatch hello.sbatch
squeue
```

`sbatch` prints the job ID and returns at once. When `squeue` no longer lists the job, read its output:

```bash
cat logs/hello-*.out
```

```
Job 4: 2 nodes (l40s-[0-1]), partition l40s
task 0 on l40s-0 (10.42.0.57): GPU 0: NVIDIA L40S (UUID: GPU-…)
task 1 on l40s-1 (10.42.0.58): GPU 0: NVIDIA L40S (UUID: GPU-…)
```

Each Slurm node is a pod with its own IP address on the pod network. Multi-node jobs talk to each other over it in chapter 4.

## Watch Slurm queue work

Submit three jobs that each want one GPU for two minutes. The cluster has two GPUs. In the login pod:

```bash
for i in 1 2 3; do
  sbatch --job-name=sleep$i --gres=gpu:1 --output=/shared/jobs/logs/%x-%j.out --wrap "sleep 120"
done
squeue
```

```
JOBID PARTITION   NAME  USER ST  TIME NODES NODELIST(REASON)
    7      l40s sleep3  root PD  0:00     1 (Resources)
    5      l40s sleep1  root  R  0:03     1 l40s-0
    6      l40s sleep2  root  R  0:03     1 l40s-1
```

The third job is pending (`PD`) with reason `Resources`: Slurm holds it until a GPU frees up, then starts it on its own. Ask Slurm when it expects to start it, then cancel it:

```bash
squeue --start
scancel --name=sleep3
```

A **job array** submits many similar tasks at once. Slurm runs as many as fit, two here, and queues the rest:

```bash
sbatch --array=0-5 --gres=gpu:1 --output=/shared/jobs/logs/array-%A_%a.out \
  --wrap 'echo "task $SLURM_ARRAY_TASK_ID on $(hostname)"; sleep 20'
squeue
```

When the array finishes, `cat /shared/jobs/logs/array-*.out` shows six tasks spread over both nodes.

## What Kubernetes sees

In the System Console, while a job runs:

```bash
kubectl -n slurm get pods
kubectl -n slurm exec slurm-worker-l40s-0 -c slurmd -- ps -eo pid,user,args | grep -E 'slurmstepd|sleep'
```

The pod list doesn't change: a Slurm job is a set of processes that `slurmd` starts inside its pod, not a new pod. Kubernetes decides which pods are Slurm nodes and what hardware they get; Slurm decides which job runs where, and when. Compare this with Run:ai in Lab 2, where every workload is its own pod.

Accounting is off in this blueprint, so `sacct` has no history; use `squeue` for running jobs and `scontrol show job <id>` while Slurm still remembers a finished job (a few minutes).

**Checkpoint:** `sinfo` shows two nodes with one GPU each, `hello` ran on both nodes, and you saw a job wait with reason `Resources`. Continue to [Multi-node training](04-train.md).
