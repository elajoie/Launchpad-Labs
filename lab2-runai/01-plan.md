# 1. Plan and verify

The goal is a working Run:ai installation on this one server: the control plane (UI, API, databases) and the Run:ai cluster (scheduler and agents) side by side, managed as one SUSE AI Factory blueprint.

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

# Operator version: 2.5.0 or later
kubectl -n aif-operator get deployments -L helm.sh/chart
```

If the operator is still 2.4.x, upgrade it to 2.5.0 first with the registry-credentials step in [Lab 1, Plan and verify](../lab1-token-factory/01-plan.md) (`helm upgrade … --reset-then-reuse-values`).

Record the answers. If `prometheuses.monitoring.coreos.com` exists, untick `prometheus-operator` at install time. If it is missing, keep it.

The hardware minimum is NVIDIA's documented minimum for Run:ai with the control plane and cluster on one cluster. Below it, preflight fails. Chapter 4 shows how an administrator can lower a threshold for a lab, but NVIDIA does not support Run:ai below its documented minimum.

## Check credentials

| Credential | Where it is used |
| --- | --- |
| NVIDIA NGC API key entitled to Run:ai | The `nvidia-runai` chart repository and Run:ai images on `nvcr.io` are gated. Configure the key in **SUSE AI Factory › Settings**. A key without the Run:ai entitlement fails with `403` on chart download or image pull. |
| SUSE Application Collection | Prerequisite charts, and the Prometheus config-reloader image used by the Run:ai cluster. |

Complete [the environment login and account setup](overview.md) first if you have not.

## Plan the Run:ai address

By default the Run:ai UI is at `https://runai.<node-ip>.sslip.io`, where `<node-ip>` is the server's IP address. sslip.io is a public DNS service that resolves that name to the IP inside it, so the server must reach public DNS, and your browser must reach the node IP. The domain and ingress class cannot be changed after install.

Run:ai uses its own self-signed CA, so your browser shows a certificate warning until you trust that CA.

**Checkpoint:** the server meets the hardware minimum, a default StorageClass and an IngressClass exist, you know which prerequisites to untick, and your NGC key is entitled to Run:ai. Continue to [Install Run:ai](02-deploy.md).
