# Launchpad Labs: SUSE AI Factory with NVIDIA

Hands-on NVIDIA LaunchPad labs for **SUSE AI Factory with NVIDIA 2.5.0**. Each lab is a self-contained folder with its LaunchPad guide (Docsify pages: `overview.md`, numbered chapters, `_sidebar.md`, `_coverpage.md`) and any files it deploys.

| Lab | Folder | What you build |
| --- | --- | --- |
| 1 | [`lab1-token-factory`](lab1-token-factory/) | A private token factory: NVIDIA Dynamo disaggregated serving behind a LiteLLM gateway with virtual keys, team budgets, rate limits and per-token metering, deployed as one custom blueprint ordered with `dependsOn` |
| 2 | [`lab2-runai`](lab2-runai/) | NVIDIA Run:ai 2.26 installed with the bundled NVIDIA RunAI blueprint, then a project, credential, Git and PVC data sources, and a JupyterLab workspace that fine-tunes a model with LoRA |
| 3 | [`lab3-slurm`](lab3-slurm/) | A Slurm cluster on Kubernetes with Slinky (SchedMD, now part of NVIDIA) from SUSE Application Collection, packaged as a custom blueprint: two single-GPU Slurm nodes by default (or one GPU with `configure.sh 1 1`), batch and interactive jobs, multi-node LoRA fine-tuning with `torchrun`, and drain, scale and upgrade operations |

## Environment

The labs target the LaunchPad environment **SUSE AI Factory: SUSE Linux Enterprise Server 16.1 – 2x L40S (PCIe)**: one RKE2 node, two NVIDIA L40S GPUs, Rancher Prime, the NVIDIA GPU Operator, the `nfs-client` StorageClass and SUSE AI Factory with NVIDIA 2.5.0. Labs 1 and 2 use both GPUs, and Lab 3 does by default: run them on separate reservations, or remove one lab's workload before starting the next.

## Getting the files

```bash
git clone https://github.com/elajoie/Launchpad-Labs.git ~/launchpad-labs
```

Each lab's guide says which folder to work in.

## Releases

- **v2.5.0**: Lab 1 for SUSE AI Factory with NVIDIA 2.5.0 (one blueprint, `dependsOn`, inline `aif-overlay`).
