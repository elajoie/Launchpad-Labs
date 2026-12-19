# 1. Plan and verify

The goal of the first two chapters is a working Run:ai installation on this one server: the control plane (UI, API, databases) and the Run:ai cluster (scheduler and agents) side by side, managed as one SUSE AI Factory blueprint. Chapters 3–7 then use it to run a fine-tuning workload.

## What the blueprint installs

The **NVIDIA RunAI 1.0.0** blueprint (source **Nvidia**) ships with SUSE AI Factory 2.5.0. Its seven components deploy in `dependsOn` order:

| Order | Component | Namespace | Waits for | What it does | On LaunchPad |
| --- | --- | --- | --- | --- | --- |
| 1 | `local-path-provisioner` | `local-path-storage` | none | Default StorageClass | **Untick**: `nfs-client` is already the default |
| 1 | `cert-manager` | `cert-manager` | none | Certificate management | **Untick**: already installed |
| 1 | `prometheus-operator` | `monitoring` | none | Prometheus Operator and its CRDs, Grafana off | Untick only if the CRDs already exist (check below) |
| 1 | `gpu-operator` | `gpu-operator` | none | NVIDIA GPU Operator v26.3.3 | **Untick**: already installed in `nvidia-gpu-operator` |
| 2 | `aif-overlay` (release `runai-setup`) | `runai-backend` | the three above | Run:ai CA and issuer, `runai` namespace, `clusters.run.ai` CRD, preflight checks | **Required**, never untick |
| 3 | `control-plane` (release `runai-backend`) | `runai-backend` | `aif-overlay` | Run:ai UI, API, databases, and the registrar | Required |
| 4 | `runai-cluster` | `runai` | `control-plane` | Run:ai scheduler and cluster agents, connected through the registrar | Required |

A component's `dependsOn` only counts components you leave enabled, so unticking prerequisites the cluster already has does not stall the rollout. Installing a second copy of cert-manager, Prometheus Operator or the GPU Operator conflicts with the existing one.

## Check the server

Run:ai's preflight checks the cluster before the control plane installs. Check the same things now. Open **System Console** and run:

```bash
# Hardware: preflight needs at least 20 CPU cores, 32 GB memory allocatable and 160 GB node disk
kubectl get nodes -o custom-columns=NAME:.metadata.name,CPU:.status.allocatable.cpu,MEM:.status.allocatable.memory,DISK:.status.capacity.ephemeral-storage
kubectl get nodes -o json | jq '.items[].status.allocatable["nvidia.com/gpu"]'

# Storage: a default StorageClass (expect nfs-client marked "(default)")
kubectl get storageclass

# Ingress: an IngressClass; Run:ai uses the cluster's default one
kubectl get ingressclass

# Existing components the blueprint must not install twice
kubectl get crd certificates.cert-manager.io                  # cert-manager present
kubectl get crd prometheuses.monitoring.coreos.com            # Prometheus Operator present?
kubectl -n nvidia-gpu-operator get pods | head -5             # GPU Operator present

# Operator version: expect 2.5.0
kubectl -n aif-operator get deployments -L helm.sh/chart

# GPU driver: the lab's PyTorch container (CUDA 13.5) needs driver 580 or later
kubectl -n nvidia-gpu-operator exec ds/nvidia-driver-daemonset -- nvidia-smi --query-gpu=name,driver_version --format=csv
```

If the last command reports that no driver DaemonSet exists, the driver is preinstalled on the host. Run `nvidia-smi` in the System Console instead.

Record the answers. If `prometheuses.monitoring.coreos.com` exists, untick `prometheus-operator` at install time. If it is missing, keep it.

The hardware minimum is NVIDIA's documented minimum for Run:ai with the control plane and cluster on one cluster. Below it, preflight fails. Chapter 7 shows how an administrator can lower a threshold for a lab, but NVIDIA does not support Run:ai below its documented minimum.

## Check credentials

| Credential | Where it is used |
| --- | --- |
| NVIDIA NGC API key entitled to Run:ai | The `nvidia-runai` chart repository and Run:ai images on `nvcr.io` are gated. Configure the key in **SUSE AI Factory › Settings**. A key without the Run:ai entitlement fails with `403` on chart download or image pull. |
| SUSE Application Collection | Prerequisite charts, and the Prometheus config-reloader image used by the Run:ai cluster. |
| Hugging Face access token (read) | Stored as a Run:ai credential in chapter 4 and passed to the notebook as `HF_TOKEN`. The lab's model, Qwen2.5-1.5B-Instruct, is not gated, so the token mainly avoids anonymous download limits; you need it for gated models such as Llama. Create one at [huggingface.co/settings/tokens](https://huggingface.co/settings/tokens). |

The workspace image, `nvcr.io/nvidia/pytorch:26.11-py3`, is public on NGC and needs no pull secret. The server also needs outbound HTTPS to `huggingface.co`, `pypi.org` and `github.com` for the model, the Python libraries and the notebook.

Complete [the environment login and account setup](overview.md) first if you have not.

## Plan the Run:ai address

By default the Run:ai UI is at `https://runai.<node-ip>.sslip.io`, where `<node-ip>` is the server's IP address. sslip.io is a public DNS service that resolves that name to the IP inside it, so the server must reach public DNS, and your browser must reach the node IP. The domain and ingress class cannot be changed after install.

Run:ai uses its own self-signed CA, so your browser shows a certificate warning until you trust that CA.

The JupyterLab workspace in chapter 6 opens under the same address, at `https://runai.<node-ip>.sslip.io/lab/lora-lab` (path-based routing: `/<project>/<workload>`). If your browser reaches the Run:ai UI, it reaches JupyterLab too.

**Checkpoint:** the server meets the hardware minimum, a default StorageClass and an IngressClass exist, you know which prerequisites to untick, your NGC key is entitled to Run:ai, the GPU driver is 580 or later, and you have a Hugging Face token. Continue to [Install Run:ai](02-deploy.md).
