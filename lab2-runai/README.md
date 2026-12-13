# Lab 2: Run GPU Workloads with NVIDIA Run:ai through SUSE AI Factory with NVIDIA

NVIDIA LaunchPad lab: install NVIDIA Run:ai 2.26 (control plane and cluster) with the **NVIDIA RunAI 1.0.0** blueprint that ships with SUSE AI Factory with NVIDIA 2.5.0, then schedule a GPU workload through Run:ai.

| Path | What it is |
| --- | --- |
| `overview.md`, `01-plan.md` … `04-operate.md`, `_sidebar.md`, `_coverpage.md` | The LaunchPad lab guide (Docsify pages) |

The blueprint itself is built into the AI Factory operator; this lab has no blueprint file of its own.

## Requirements

- SUSE AI Factory with NVIDIA **2.5.0** or later.
- One cluster with at least 20 CPU cores, 32 GB memory, 160 GB node disk and an NVIDIA GPU, a default StorageClass and an IngressClass.
- An NVIDIA NGC API key entitled to Run:ai, and SUSE Application Collection access.

## Catalog listing

| Use | Text |
| --- | --- |
| Lab title | Run GPU Workloads with NVIDIA Run:ai through SUSE AI Factory with NVIDIA |
| Catalog card (≈50 words) | Install NVIDIA Run:ai with one click from the NVIDIA RunAI blueprint in SUSE AI Factory with NVIDIA 2.5.0. Fit the blueprint to an existing cluster, pass Run:ai's preflight checks, connect the cluster, and schedule a GPU job against a project quota on two L40S GPUs. |
| Track / series | SUSE AI Factory with NVIDIA – Lab 2 of N |
