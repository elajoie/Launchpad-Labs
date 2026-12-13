# Lab 1: Build a Governed Token Factory through SUSE AI Factory with NVIDIA 2.5

NVIDIA LaunchPad lab: NVIDIA Dynamo disaggregated serving behind a LiteLLM gateway with virtual keys, team budgets, rate limits and per-token metering, deployed as **one SUSE AI Factory blueprint** on two NVIDIA L40S GPUs.

This folder holds everything for Lab 1:

| Path | What it is |
| --- | --- |
| `overview.md`, `01-plan.md` … `05-operate.md`, `_sidebar.md`, `_coverpage.md`, `assets/`, `_images/` | The LaunchPad lab guide (Docsify pages) |
| `blueprints/dynamo-token-factory-2gpu-1.0.0.yaml` | The lab blueprint: Dynamo platform → serving graph (1 prefill + 1 decode) → LiteLLM, ordered with `dependsOn` |
| `blueprints/dynamo-token-factory-2gpu-1.1.0.yaml` | Optional step in chapter 4: two aggregated workers with KV-aware routing |

## Requirements

- SUSE AI Factory with NVIDIA **2.5.0** or later (operator chart `aif-operator` 2.5.0). The blueprints use `dependsOn`, `kustomize` and the built-in `aif-overlay` chart, which 2.4.x rejects.
- A single RKE2 node with two free NVIDIA GPUs (48 GB or more each) and an `nfs-client` StorageClass.
- NGC, SUSE Application Collection and SUSE Registry entitlements, and a Hugging Face token.

## Quick start

```bash
git clone https://github.com/elajoie/Launchpad-Labs.git ~/launchpad-labs
cp -r ~/launchpad-labs/lab1-token-factory ~/lab1 && cd ~/lab1
# create namespace token-factory and the Secrets listed in the blueprint description, then:
DB_PASSWORD=$(openssl rand -hex 24)
sed -i "s/ChangeMe-litellm-db-password/$DB_PASSWORD/g" blueprints/dynamo-token-factory-2gpu-*.yaml
kubectl apply -f blueprints/dynamo-token-factory-2gpu-1.0.0.yaml
```

Then install **Dynamo Token Factory (2 GPU) 1.0.0** from **SUSE AI Factory › Blueprints** into `token-factory`. The full walkthrough starts in [overview.md](overview.md).

## Editing the lab pages

This bundle contains editable Markdown pages and the images used by the current live guide.

1. Clone this repository.
2. Open it in a Markdown editor, such as Visual Studio Code.
3. Start with overview.md. In VS Code, use Open Preview to see formatted Markdown.
4. Edit the numbered pages for the lab steps. Keep filenames and relative image paths intact.
5. _sidebar.md contains the chapter navigation. _coverpage.md contains the portal landing-page text.
6. Commit and push, or send the edited files when you want the changes reviewed and published.

No Git checkout, Ansible, or LaunchPad API access is needed to edit these files.

The files are a snapshot of the live experience on December 6, 2026, including its current title and bring-your-own-token guidance. Live service links and node details refer to that deployment; they will need refreshing for a different instance. Instructions that obtain credentials are examples for participants; the bundle does not include runtime credentials or provisioning configuration.

The pages are editing sources, not a standalone copy of the LaunchPad web portal. Opening a Markdown preview does not execute the lab commands. Publishing edits is a separate step; editing this ZIP does not modify the live instance.

## Catalog listing

This lab runs on the LaunchPad environment **SUSE AI Factory: SUSE Linux Enterprise Server 16.1 – 2x L40S (PCIe)** with **SUSE AI Factory with NVIDIA 2.5.0**.

| Use | Text |
| --- | --- |
| Lab title | Build a Governed Token Factory through “SUSE AI Factory with NVIDIA” |
| Catalog card (≈50 words) | Package NVIDIA Dynamo disaggregated serving and a LiteLLM gateway as one versioned SUSE AI Factory blueprint. Deploy it with one click on two L40S GPUs, issue metered virtual keys to teams, enforce budgets and rate limits, and watch KV-cache reuse cut prompt-processing work. |
| Track / series | SUSE AI Factory with NVIDIA – Lab 1 of N |
