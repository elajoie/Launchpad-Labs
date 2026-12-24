# 3. First jobs

Slurm users work from a login node: they look at the cluster with `sinfo`, run short interactive commands with `srun`, and submit batch scripts with `sbatch`. Slurm queues each job until the resources it asked for are free.

Commands in this chapter run either in the **System Console** or **in the login pod**. In the System Console, keep the login pod's name in a variable:

```bash
LOGIN=$(kubectl -n slurm get pods -o name | grep slurm-login | head -1); echo $LOGIN
```

## Copy the job scripts to the shared volume

Every Slurm node and the login pod mount `slurm-shared` at `/shared`. Copy the job scripts, the cluster size from `configure.sh` and Lab 2's training data there. In the System Console:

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

You see `cluster.env`, `env.sh`, `hello.sbatch`, `node.sh`, `setup-env.sbatch`, `slurm_rest.py`, `train-ddp.sbatch`, `train_lora_ddp.py`, and the two `triage-*.jsonl` files.

Then open a shell in the login pod with `kubectl -n slurm exec -it $LOGIN -- bash`. Every login shell in this lab starts by loading the cluster size, so the commands below fit your cluster:

```bash
source /shared/jobs/cluster.env && echo "$WORKERS worker(s) x $GPUS_PER_WORKER GPU(s) = $TOTAL_GPUS GPU(s)"
[[ $(scontrol show partition l40s -o) =~ TotalNodes=([0-9]+) ]]; echo "Slurm has ${BASH_REMATCH[1]} l40s node(s)"
```

The two numbers of workers must match. If they don't, `cluster.env` comes from a different `configure.sh` run than the installed blueprint: run `./configure.sh` again with the size you installed, and copy the job files again.

The setup job in chapter 4 downloads software, so check now that the Slurm nodes reach the internet. In the login pod:

```bash
srun python3 -c "
import urllib.request as u
for url in ('https://github.com', 'https://pypi.org/simple/', 'https://download.pytorch.org/whl/cu128/torch/', 'https://huggingface.co/api/models/Qwen/Qwen2.5-1.5B-Instruct'):
    try: print(u.urlopen(url, timeout=15).status, url)
    except Exception as e: print('FAIL', url, e)
"
```

Each line should start with `200`.

## Inspect the nodes

In the login pod:

```bash
sinfo -N -l
scontrol show node l40s-0 | grep -E 'NodeName|CPUTot|RealMemory|Gres|State'
scontrol show partition l40s | grep -E 'PartitionName|Nodes|Default|State'
```

Each Slurm node has the CPUs and memory from its pod limits, 6 CPUs and about 24 GiB per GPU, and `Gres=gpu:N` for its GPUs. Slurm doesn't know these are pods; to Slurm they are compute nodes. `scontrol show node -d l40s-0 | grep -i gres` shows the GPUs `AutoDetect` found, with their GPU type and index.

## Run interactive commands

`srun` runs a command as a job step and waits for it. In the login pod:

```bash
srun bash -c 'echo $HOSTNAME'                                   # one task, on whichever node is free
srun --nodes=$WORKERS bash -c 'echo $HOSTNAME'                  # one task on each node
srun --gres=gpu:1 nvidia-smi -L                                 # a job that asks for one GPU
srun --nodes=$WORKERS --gres=gpu:$GPUS_PER_WORKER nvidia-smi -L # every GPU, node by node
srun --gres=gpu:1 bash -c 'echo "$HOSTNAME: CUDA_VISIBLE_DEVICES=$CUDA_VISIBLE_DEVICES"'
```

The fourth command lists each GPU UUID once: each Slurm node sees only the GPUs Kubernetes gave its pod. On a worker with two GPUs, the third command lists one of them: GPU binding gives the job only the GPU it asked for. With `--no-bind`, it lists both, because Slurm then counts GPUs but does not hide the ones a job didn't ask for. The last command shows the GPU index Slurm gave the job; with binding off, `CUDA_VISIBLE_DEVICES` stays empty.

## Submit a batch job

A batch script is a shell script whose `#SBATCH` lines are the job's resource request. Look at `hello.sbatch`, then submit it. In the login pod:

```bash
cd /shared/jobs
cat hello.sbatch
sbatch --nodes=$WORKERS --gres=gpu:$GPUS_PER_WORKER hello.sbatch     # options override the #SBATCH lines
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

This is the output for two workers. Each Slurm node is a pod with its own IP address on the pod network. Multi-node jobs talk to each other over it in chapter 4.

## Watch Slurm queue work

Submit one more two-minute, one-GPU job than the cluster has GPUs. In the login pod:

```bash
for i in $(seq 1 $((TOTAL_GPUS + 1))); do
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

With two GPUs, the third job is pending (`PD`) with reason `Resources`: Slurm holds it until a GPU frees up, then starts it on its own. Ask Slurm when it expects to start it, then cancel it:

```bash
squeue --start
scancel --name=sleep$((TOTAL_GPUS + 1))
```

A **job array** submits many similar tasks at once. Slurm runs as many as fit, one per GPU, and queues the rest:

```bash
sbatch --array=0-5 --gres=gpu:1 --output=/shared/jobs/logs/array-%A_%a.out \
  --wrap 'echo "task $SLURM_ARRAY_TASK_ID on $HOSTNAME"; sleep 20'
squeue
```

When the array finishes, `cat /shared/jobs/logs/array-*.out` shows six tasks spread over the workers.

## What Kubernetes sees

In the System Console, while a job runs:

```bash
kubectl -n slurm get pods
kubectl -n slurm exec slurm-worker-l40s-0 -c slurmd -- python3 -c '
import os
for pid in sorted(filter(str.isdigit, os.listdir("/proc")), key=int):
    try: args = open("/proc/%s/cmdline" % pid, "rb").read().replace(b"\0", b" ").decode().strip()
    except OSError: continue
    if pid != str(os.getpid()) and ("slurmstepd" in args or "sleep" in args): print(pid, args)
'
```

The pod list doesn't change: a Slurm job is a set of processes that `slurmd` starts inside its pod, not a new pod. Kubernetes decides which pods are Slurm nodes and what hardware they get; Slurm decides which job runs where, and when. Compare this with Run:ai in Lab 2, where every workload is its own pod.

Accounting is off in this blueprint, so `sacct` has no history; use `squeue` for running jobs and `scontrol show job <id>` while Slurm still remembers a finished job (a few minutes).

**Checkpoint:** `sinfo` shows one node per worker with its GPUs, `hello` ran on every node, and you saw a job wait with reason `Resources`. Continue to [Multi-node training](04-train.md).
