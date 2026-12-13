# 2. Install Run:ai

## Free the GPUs

Run:ai's scheduler takes over GPU scheduling. Make sure no other workload, such as Lab 1's token factory, holds the GPUs:

```bash
kubectl get pods -A -o json | jq -r '.items[] | select(.spec.containers[].resources.limits["nvidia.com/gpu"]) | "\(.metadata.namespace)/\(.metadata.name)"' | sort -u
```

Only GPU Operator pods, or nothing, should be listed. Delete other GPU workloads in **SUSE AI Factory › Workloads** first.

## Install the blueprint

1. In Rancher, open **SUSE AI Factory › Blueprints** and select **NVIDIA RunAI** (source **Nvidia**, version **1.0.0**). Read its description: it lists every component and setting.
2. Click **Install**. **Target cluster:** the LaunchPad cluster. Each component keeps its own namespace.
3. **Configuration:** untick the components the cluster already has, as you recorded in [Plan and verify](01-plan.md):
    - `local-path-provisioner`
    - `cert-manager`
    - `gpu-operator`
    - `prometheus-operator`, only if `prometheuses.monitoring.coreos.com` already exists
4. Leave `aif-overlay`, `control-plane` and `runai-cluster` ticked, with their default values. The control plane picks the domain and ingress class itself.
5. Click **Install**.

The operator creates an `AIWorkload` and one Fleet bundle per component, deployed in order: **prerequisites → setup and preflight → control plane → cluster**.

## Follow the rollout

```bash
# Setup and preflight (aif-overlay, release runai-setup)
kubectl -n runai-backend get pods -l app.kubernetes.io/name=runai-preflight
kubectl -n runai-backend get cm runai-preflight-result -o jsonpath='{.data.findings}'; echo

# Control plane
kubectl -n runai-backend get pods -w
```

Preflight writes its findings to the `runai-preflight-result` ConfigMap. While a check fails, the install waits at `aif-overlay`, and the readiness event of the preflight pod names the failure:

```bash
kubectl -n runai-backend describe pod -l app.kubernetes.io/name=runai-preflight | tail -20
```

Fix what it reports; Chapter 4 lists common findings. Once preflight passes, the control plane installs. Its pods pull large images from `nvcr.io` and run database migrations, so allow 10–20 minutes.

## Watch registration

The control plane's registrar creates the cluster record in Run:ai and writes the connection values that the Run:ai cluster component reads. It waits until the Run:ai ingress has an address:

```bash
kubectl -n runai-backend get ingress runai-backend-ingress
kubectl -n runai-backend get cm runai-install-info -o yaml | grep -E 'domain|clusterName|lastError|lastSuccess|wildcardCertificate'
```

`domain` shows the Run:ai address, and an empty `lastError` with a recent `lastSuccess` means registration worked. Then the cluster component installs:

```bash
kubectl -n runai get pods -w
```

**Checkpoint:** all pods in `runai-backend` and `runai` are Running or Completed, the workload shows **Active** on **SUSE AI Factory › Workloads**, and `runai-install-info` shows the domain with no error. Continue to [Run a GPU workload](03-use.md).
