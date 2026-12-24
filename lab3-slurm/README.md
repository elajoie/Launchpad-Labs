# Lab 3: Run Multi-Node GPU Jobs with Slurm on Kubernetes through SUSE AI Factory with NVIDIA

NVIDIA LaunchPad lab: package the Slinky charts (developed by SchedMD, now part of NVIDIA) from SUSE Application Collection (`slurm-operator` and `slurm` 1.3.0, Slurm 26.05.6) as a SUSE AI Factory blueprint, install a Slurm cluster whose Slurm nodes own the L40S GPUs (by default two nodes with one GPU each), run interactive and batch jobs, and fine-tune Qwen2.5-1.5B-Instruct with LoRA data-parallel across them.

| Path | What it is |
| --- | --- |
| `overview.md`, `01-plan.md` … `06-clean-up.md`, `_sidebar.md`, `_coverpage.md`, `assets/` | The LaunchPad lab guide (Docsify pages) |
| `blueprints/slurm-gpu-1.0.0.yaml` | Operator plus a Slurm cluster: NodeSet `l40s` (2 × 1 GPU by default), login pod, REST API, shared `/shared` volume |
| `blueprints/slurm-gpu-1.1.0.yaml` | Adds NodeSet `cpu` (2 CPU-only nodes, partition `cpu`) for the upgrade exercise |
| `jobs/hello.sbatch` | Two-node smoke test |
| `configure.sh`, `jobs/cluster.env` | Sets the cluster size, workers × GPUs per worker, and GPU binding in both blueprints, and records it for the jobs: `./configure.sh 1 1` runs the lab on one GPU, `./configure.sh per-node` gives one Slurm node per GPU server (VMs, bare-metal RKE2) |
| `jobs/slurm_rest.py` | Slurm REST API client using only the Python standard library (the login image has no `curl`) |
| `jobs/setup-env.sbatch`, `jobs/env.sh` | Builds Python 3.12, PyTorch 2.9.1 (CUDA 12.8) and the Hugging Face libraries on `/shared`, and caches the model |
| `jobs/train-ddp.sbatch`, `jobs/train_lora_ddp.py` | Multi-node LoRA fine-tuning with `srun` + `torchrun` over NCCL; uses Lab 2's dataset |
| `QA.md` | Raw steps for QA testing |

## Requirements

- SUSE AI Factory with NVIDIA **2.5.0** or later, with Application Collection credentials (SUSE AI subscription for Slurm Operator, Prime for Slurm Cluster).
- cert-manager, the NVIDIA GPU Operator, StorageClass `nfs-client` with `ReadWriteMany`, and a namespace that allows privileged pods.
- Two free GPUs (driver 570 or later), about 14 CPUs and 52 GiB memory for the Slurm pods. One GPU, 8 CPUs and 28 GiB is enough with `./configure.sh 1 1`, without the multi-node parts.
- Outbound HTTPS to `github.com`, `download.pytorch.org`, `pypi.org` and `huggingface.co` for the setup job.

## Catalog listing

| Use | Text |
| --- | --- |
| Lab title | Run Multi-Node GPU Jobs with Slurm on Kubernetes through SUSE AI Factory with NVIDIA |
| Catalog card (≈50 words) | Install a Slurm cluster on Kubernetes with Slinky from SUSE Application Collection, packaged as a SUSE AI Factory blueprint. Turn two NVIDIA L40S GPUs into two Slurm nodes, submit and queue jobs from a login node, fine-tune a model with LoRA across both nodes, then drain, scale and upgrade the cluster. |
| Track / series | SUSE AI Factory with NVIDIA – Lab 3 of N |
