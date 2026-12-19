# Lab 2: Fine-tune a Model with LoRA on NVIDIA Run:ai through SUSE AI Factory with NVIDIA

NVIDIA LaunchPad lab: install NVIDIA Run:ai 2.26 (control plane and cluster) with the **NVIDIA RunAI 1.0.0** blueprint that ships with SUSE AI Factory with NVIDIA 2.5.0. Then follow Run:ai's five workload steps (project, credential, data source, interactive workload, clean-up) to fine-tune Qwen2.5-1.5B-Instruct with LoRA in a JupyterLab workspace on one L40S.

| Path | What it is |
| --- | --- |
| `overview.md`, `01-plan.md` … `07-clean-up.md`, `06b-runapy.md`, `_sidebar.md`, `_coverpage.md`, `assets/` | The LaunchPad lab guide (Docsify pages) |
| `notebooks/lora-finetune.ipynb` | The LoRA fine-tuning notebook the workspace runs |
| `notebooks/runapy-automation.ipynb` | Optional: the same steps through the Run:ai API with runapy, submitting the fine-tuning as a training workload |
| `notebooks/make_dataset.py`, `notebooks/data/` | The incident-triage dataset (320 training, 60 held-out tickets) and the script that generates it |
| `QA.md` | Raw steps for QA testing |

The blueprint itself is built into the AI Factory operator; this lab has no blueprint file of its own. The workspace reads the notebook from this repository through a Run:ai Git data source.

## Requirements

- SUSE AI Factory with NVIDIA **2.5.0** or later.
- One cluster with at least 20 CPU cores, 32 GB memory, 160 GB node disk and an NVIDIA GPU (driver 580 or later), a default StorageClass and an IngressClass.
- An NVIDIA NGC API key entitled to Run:ai, SUSE Application Collection access, and a Hugging Face access token.
- Outbound HTTPS to `nvcr.io`, `huggingface.co`, `pypi.org` and `github.com`.

## Catalog listing

| Use | Text |
| --- | --- |
| Lab title | Fine-tune a Model with LoRA on NVIDIA Run:ai through SUSE AI Factory with NVIDIA |
| Catalog card (≈50 words) | Install NVIDIA Run:ai with one click from the NVIDIA RunAI blueprint in SUSE AI Factory with NVIDIA 2.5.0. Create a project with a GPU quota, a credential and Git and PVC data sources, then fine-tune a language model with LoRA in a JupyterLab workspace on an NVIDIA L40S, and clean up. |
| Track / series | SUSE AI Factory with NVIDIA – Lab 2 of N |
