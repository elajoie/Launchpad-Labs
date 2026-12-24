# 4. Multi-node training

In this chapter you run the LoRA fine-tuning from [Lab 2](../lab2-runai/overview.md) as a Slurm batch job, first on one node and then data-parallel across both. The model, dataset and method are the same, so the results are comparable: Qwen2.5-1.5B-Instruct learns to turn incident tickets into one line of JSON.

## Build the shared software environment

The SUSE `slurmd` image contains Slurm, not PyTorch. HPC sites usually keep their software on a shared file system instead of in node images, and this lab does the same: one job installs a Python environment on `/shared`, and every later job uses it.

`setup-env.sbatch` runs on one GPU node and:

1. downloads [uv](https://docs.astral.sh/uv/), a Python package manager, to `/shared/uv`;
2. creates `/shared/venv` with Python 3.12, PyTorch 2.9.1 built for CUDA 12.8, and the Hugging Face libraries Lab 2 used (Transformers 5.27.1, PEFT 0.22.0, Datasets 5.2.0, Accelerate 1.16.0);
3. tests CUDA on the node's L40S;
4. downloads Qwen2.5-1.5B-Instruct to `/shared/hf-cache`.

In the login pod:

```bash
cd /shared/jobs
sbatch setup-env.sbatch
squeue
tail -f logs/setup-env-*.out          # Ctrl+C to stop following
```

It takes 5–15 minutes, mostly downloading PyTorch's CUDA libraries. It ends with:

```
torch 2.9.1+cu128 CUDA 12.8 | transformers 5.27.1 | peft 0.22.0
GPU: NVIDIA L40S
model cached at /shared/hf-cache/hub/models--Qwen--Qwen2.5-1.5B-Instruct/snapshots/…
== environment ready
```

## How the training job works

Open `train-ddp.sbatch`:

- **`#SBATCH --nodes=2 --ntasks-per-node=1 --gres=gpu:1`**: two nodes, one task and one GPU on each.
- **Rendezvous**: the first node of the allocation, from `scontrol show hostnames`, hosts it. `srun hostname -i` on that node returns its pod IP address.
- **NCCL settings**: the two Slurm nodes are pods, so NVIDIA NCCL moves gradients over the pod network with TCP sockets. InfiniBand, GPU peer-to-peer and shared memory are switched off.
- **`srun torchrun …`**: `srun` starts one `torchrun` agent per node; each starts one training process on its GPU. PyTorch's `c10d` rendezvous connects them into one job.

`train_lora_ddp.py` loads the model, adds LoRA adapters, and trains with Hugging Face Trainer, which wraps the model in `DistributedDataParallel`. Each step, every GPU trains on its own 8 tickets and NCCL averages the LoRA gradients, so two nodes take half as many steps per epoch. At the end, rank 0 scores the adapter on the 60 held-out tickets and saves it under `/shared/runs`.

## Train on one node

Command-line options override the script's `#SBATCH` lines. In the login pod:

```bash
cd /shared/jobs
sbatch --nodes=1 train-ddp.sbatch
squeue
```

When it finishes, read the result:

```bash
grep -E '^\[rank|RESULT' logs/lora-ddp-*.out
```

```
[rank 0/1] l40s-0 NVIDIA L40S
RESULT {"run": "lora-ddp-12-n1", "nodes": 1, "gpus": 1, "global_batch": 8, "steps": 120, "train_seconds": …, "train_loss": …, "scores_percent": {…}}
```

## Train on two nodes

```bash
sbatch train-ddp.sbatch
squeue                                 # one job, NODELIST l40s-[0-1]
```

While it runs, watch both GPUs from the System Console:

```bash
nvidia-smi --query-gpu=index,utilization.gpu,memory.used --format=csv -l 2      # Ctrl+C to stop
```

Then compare the two runs in the login pod:

```bash
grep -h RESULT logs/lora-ddp-*.out | sed 's/^RESULT //' | /shared/venv/bin/python -c "
import sys, json
for line in sys.stdin:
    r = json.loads(line)
    print(r['nodes'], 'node(s):', r['steps'], 'steps,', r['train_seconds'], 's, loss', r['train_loss'],
          '| all three fields correct:', r['scores_percent']['all three'], '%')
"
```

What to look for:

- **Two nodes, half the steps.** The global batch doubles from 8 to 16 tickets, so an epoch takes 20 steps instead of 40: 60 steps in total instead of 120.
- **Faster, but not twice as fast.** Each step now waits for gradients to cross the pod network. The adapter is small, about 18 million parameters, so the overhead is modest; for full fine-tuning of larger models the network decides how well training scales, which is why GPU clusters use NVLink and InfiniBand or RoCE.
- **Similar quality.** Both runs train on the same data for the same number of epochs, so the held-out scores should be close to each other and to your Lab 2 result.

The adapters are in `/shared/runs/<run name>/adapter`, a few tens of megabytes each.

## Where Slurm fits

| | Run:ai workspace (Lab 2) | Slurm batch job (Lab 3) |
| --- | --- | --- |
| Unit of work | A pod per workload | Processes in long-running `slurmd` pods |
| How you start it | UI, API or CLI; interactive tools | `sbatch` script from a login node |
| Multi-node | Distributed workloads (operators such as PyTorchJob) | Built in: `--nodes`, `srun`, one job across nodes |
| Software | Container image per workload | Shared file system, or containers with Pyxis and enroot |
| Waiting work | Queued against project quotas, can preempt | Queued by partition, priority and resources |

Many organizations run both on the same platform: Slurm for teams that already work in batch scripts, Kubernetes-native schedulers for everything else. Slinky's second component, **Slurm Bridge**, goes one step further: Slurm schedules selected Kubernetes pods too, so both kinds of work share one queue and one set of nodes.

**Checkpoint:** the setup job printed `environment ready`, and you have `RESULT` lines for a one-node and a two-node run. Continue to [Operate](05-operate.md).
