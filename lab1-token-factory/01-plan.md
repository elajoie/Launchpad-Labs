# 1. Plan and verify

The goal is an inference service with a single governed entry point. Teams send OpenAI-compatible requests to LiteLLM. Dynamo handles inference behind that gateway, and SUSE AI Factory manages the components as versioned blueprints.

## Understand the serving path

![Token factory architecture: LiteLLM gateway, Dynamo frontend, separate L40S prefill and decode workers, and shared model storage](assets/token-factory-architecture.png)

A request enters LiteLLM with a team's key and goes to the Dynamo frontend. It is prefilled on GPU 0, and its KV cache moves over PCIe to GPU 1, which streams the tokens back. The Dynamo operator in `dynamo-system` is the blueprint's first component; `dependsOn` makes the graph and the gateway wait for it.

The factory uses both GPUs, one for prefill and one for decode. Everything else runs on CPU.

| Component | Replicas | GPUs | Role |
| --- | --- | --- | --- |
| Dynamo Frontend + KV router | 1 | 0 | OpenAI-compatible API, tokenization, routing |
| vLLM prefill worker (Qwen3-8B, BF16) | 1 | 1 (GPU 0) | Processes prompts, publishes KV events, sends KV cache over NIXL |
| vLLM decode worker (Qwen3-8B, BF16) | 1 | 1 (GPU 1) | Receives KV cache, generates tokens |
| LiteLLM + Postgres | 1 + 1 | 0 | Keys, teams, budgets, limits, spend log |
| **Total** |  | **2** |  |

**Why disaggregate on two GPUs?** A long prompt on a shared GPU stalls token streaming for every other user while it is processed. With prefill on its own GPU, decode keeps streaming. The cost is a KV-cache copy over PCIe for each request.

## What you will build

A **token factory** is an inference service run like a utility. GPUs turn into tokens, and teams consume them through one governed API where every token is metered, budgeted and rate limited.

- **NVIDIA Dynamo** splits inference into *prefill* (prompt processing, compute-bound) and *decode* (token generation, memory-bandwidth-bound) on separate GPUs, and moves the KV cache between them with **NIXL**.
- **LiteLLM** is the front door: virtual keys, teams, budgets, TPM/RPM limits and a cost per token.
- **SUSE AI Factory** deploys it all as immutable, versioned blueprints through Fleet.

## Two-GPU sizing

- **1 prefill + 1 decode.** Each worker gets one 48 GB L40S, which holds Qwen3-8B with about 25 GB left for KV cache.
- **KV transfer runs over PCIe.** L40S has no NVLink, so NIXL uses the PCIe path.
- **One prefill worker means the router has no choice to make.** Chapter 4 measures prefix-cache reuse; its optional step switches to two aggregated workers so KV-aware routing can pick between them.

## Check the platform

Your LaunchPad server already runs SLES 16, a single-node RKE2 cluster, Rancher Prime, the NVIDIA GPU Operator and the SUSE AI Factory add-on. Confirm each before you start.

Open a terminal on the server (LaunchPad *System Console*), then run:

```bash
# 1. GPUs on the host: expect 2 x NVIDIA L40S, about 46 GB each
nvidia-smi --query-gpu=index,name,memory.total --format=csv

# 2. One Ready node and 2 allocatable GPUs
kubectl get nodes
kubectl get nodes -o json | jq '.items[].status.allocatable["nvidia.com/gpu"]'

# 3. GPU Operator healthy
kubectl -n nvidia-gpu-operator get pods

# 4. Storage class for the model cache and Postgres
kubectl get storageclass            # expect nfs-client

# 5. SUSE AI Factory operator version: 2.4.x is upgraded to 2.5.0 in the next step
helm list -A | grep -i aif
kubectl get crd blueprints.ai-factory.suse.com

# 6. Disk space for about 16 GB of weights, plus images
df -h /var/lib/rancher
```

## Give SUSE AI Factory your registry credentials

The AI Factory operator pulls charts and images from three registries. Give it a credential for each by upgrading its Helm release with a small values file.

| Key in `aif.yaml` | Registry | Username | Password |
| --- | --- | --- | --- |
| `applicationCollection` | SUSE Application Collection, `oci://dp.apps.rancher.io/charts` | Your Application Collection user (email) | An Application Collection access token |
| `nvidia` | NVIDIA NGC, e.g. `https://helm.ngc.nvidia.com/nvidia` | The literal string `$oauthtoken` | Your NGC API key (`nvapi-…`) |
| `suseRegistry` | SUSE Registry, `oci://registry.suse.com/ai/charts` | The literal string `regcode` | Your SUSE registration code |

Create `aif.yaml` with your own values. The quoted `'EOF'` stops the shell from expanding `$oauthtoken`:

```bash
cat > ~/aif.yaml <<'EOF'
credentials:
  # credential for oci://dp.apps.rancher.io/charts
  applicationCollection:
    username: "<application-collection-user>"
    password: "<application-collection-access-token>"
  # credential to pull NGC artifacts, e.g. https://helm.ngc.nvidia.com/nvidia
  nvidia:
    username: "$oauthtoken"
    password: "<ngc-api-key>"
  # credential for oci://registry.suse.com/ai/charts
  suseRegistry:
    username: "regcode"
    password: "<suse-registration-code>"
EOF
chmod 600 ~/aif.yaml
```

Apply it to the operator:

```bash
helm upgrade aif-operator oci://ghcr.io/suse/chart/aif-operator:2.5.0 \
  --namespace aif-operator --create-namespace \
  --reset-then-reuse-values -f ~/aif.yaml

kubectl -n aif-operator rollout status deploy -l app.kubernetes.io/name=aif-operator
helm list -n aif-operator      # expect chart aif-operator-2.5.0
rm ~/aif.yaml        # the values are now stored in the cluster
```

- This step also upgrades the operator to 2.5.0, which this lab needs. Check `helm version --short` first: `--reset-then-reuse-values` needs Helm 3.14 or later.
- `--reset-then-reuse-values` starts from the 2.5.0 chart's defaults and reapplies the settings the LaunchPad image was installed with; `-f` adds the credentials. Plain `--reuse-values` fails with `manager.image.tag 2.4.0 is older than this chart (2.5.0)`, because it keeps the old release's pinned image versions.
- Do this before you install the blueprint in [Deploy the factory](02-deploy.md).
- Helm keeps these values in its release history, so treat the cluster as holding your credentials and use personal or lab-scoped keys.

To confirm, open the Rancher UI from the LaunchPad *Desktop* link and check **SUSE AI Factory › Settings**:

- [ ] **NGC credentials** are set. The Dynamo chart and images come from NGC.
- [ ] **Application Collection credentials** are set. The LiteLLM image comes from `registry.suse.com`.

You also need a **Hugging Face token** (huggingface.co › Settings › Access Tokens). Qwen3-8B is not gated, but a token avoids anonymous rate limits.

On LaunchPad, Rancher and the workload share one cluster, so every `kubectl` command in this lab uses the default context.

**Checkpoint:** two L40S GPUs, allocatable `nvidia.com/gpu` of `2`, a `nfs-client` StorageClass, and an AI Factory chart version of 2.5.0 or later.

## What SUSE AI Factory 2.5 adds

This lab uses three features of SUSE AI Factory with NVIDIA 2.5.0:

- **`dependsOn`.** A component can wait for sibling components to be Ready before it deploys. One blueprint can now install the Dynamo operator and the workload that needs its CRDs.
- **Inline Kustomize overlays on `aif-overlay`.** The operator's built-in `aif-overlay` chart renders nothing itself. Its `kustomize.files` carry any Kubernetes manifests inline, so the `DynamoGraphDeployment` and its PVC ship inside the blueprint, with no Helm chart or Git repository to host.
- **A tokenless operator.** The operator no longer calls Rancher's catalog API, so **Settings › Rancher API Access** is deprecated and ignored. There is no Rancher API token, URL or certificate to configure.

## One blueprint, three components

A blueprint is a list of Helm charts. The AI Factory operator turns each one into a Fleet bundle and deploys them in `dependsOn` order.

| Order | Component (chart) | Chart source | Waits for | Delivers |
| --- | --- | --- | --- | --- |
| 1 | `dynamo-platform-enterprise` | NGC ClusterRepo `nvidia-ai-dynamo` | none | Dynamo operator and its CRDs, in `dynamo-system` |
| 2 | `aif-overlay` | Built-in `aif-builtin` | `dynamo-platform-enterprise` | `DynamoGraphDeployment` + `model-cache` PVC, in `token-factory` |
| 3 | `litellm` | SUSE ClusterRepo `suse-ai-registry` | `aif-overlay` | Gateway + Postgres, in `token-factory` |

If the Dynamo operator is already installed on the cluster, untick `dynamo-platform-enterprise` at install time; the other components still deploy in order.

**Checkpoint:** platform checks pass, both GPUs are available, and the operator has your registry credentials. Continue to [Deploy the factory](02-deploy.md).
