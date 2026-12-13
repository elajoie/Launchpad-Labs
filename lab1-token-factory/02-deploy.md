# 2. Deploy the factory

Use the [Launchpad-Labs repository](https://github.com/elajoie/Launchpad-Labs). Lab 1 lives in its `lab1-token-factory` folder, which holds one blueprint in two versions. Both select the `nfs-client` StorageClass and need SUSE AI Factory operator 2.5.0 or later.

## Create the namespace and Secrets

Blueprints never hold secrets, so create them in the target namespace first.

```bash
kubectl create namespace token-factory

# Hugging Face token, read by the vLLM workers
kubectl -n token-factory create secret generic hf-token-secret \
  --from-literal=HF_TOKEN="hf_xxxxxxxxxxxxxxxxxxxxxxxx"

# LiteLLM admin and encryption keys
kubectl -n token-factory create secret generic litellm-credentials \
  --from-literal=PROXY_MASTER_KEY="sk-$(openssl rand -hex 24)" \
  --from-literal=LITELLM_SALT_KEY="sk-$(openssl rand -hex 24)" \
  --from-literal=UI_USERNAME=admin \
  --from-literal=UI_PASSWORD='<choose-a-strong-password>'

kubectl -n token-factory get secrets
```

`LITELLM_SALT_KEY` encrypts credentials that LiteLLM stores in its database. Never change it after the first start.

**Checkpoint:** both `hf-token-secret` and `litellm-credentials` are listed.

## Get the lab files

```bash
command -v git >/dev/null || sudo zypper --non-interactive install git-core
git clone https://github.com/elajoie/Launchpad-Labs.git ~/launchpad-labs
git -C ~/launchpad-labs rev-parse --short HEAD
cp -r ~/launchpad-labs/lab1-token-factory ~/lab1     # your working copy
cd ~/lab1 && ls blueprints
```

Record the Git revision with your results. You work in the copy at `~/lab1`, so the clone stays clean. Then set a LiteLLM database password, the same one in both versions, so the optional topology upgrade keeps the database:

```bash
cd ~/lab1
DB_PASSWORD=$(openssl rand -hex 24)
sed -i "s/ChangeMe-litellm-db-password/$DB_PASSWORD/g" blueprints/dynamo-token-factory-2gpu-*.yaml
unset DB_PASSWORD
```

The edited files now contain that password. Keep them on this server; do not commit or push them.

## Review the blueprint

Open `blueprints/dynamo-token-factory-2gpu-1.0.0.yaml`. Its three components deploy in order:

```yaml
apiVersion: ai-factory.suse.com/v1alpha1
kind: Blueprint
metadata:
  name: dynamo-token-factory-2gpu-1-0-0
  labels:
    ai-factory.suse.com/blueprint-name: dynamo-token-factory-2gpu
    ai-factory.suse.com/blueprint-version: 1.0.0
spec:
  displayName: Dynamo Token Factory (2 GPU)
  source: Custom
  version: 1.0.0
  components:
    - chartName: dynamo-platform-enterprise     # 1. Dynamo operator + CRDs
      chartRepo: nvidia-ai-dynamo               # check: kubectl get clusterrepos | grep dynamo
      chartVersion: 1.7.0
      targetNamespace: dynamo-system
      vendor: nvidia                            # injects the NGC pull secret
      values:
        global:
          etcd:          { install: false }
          nats:          { install: false }
          grove:         { install: false, enabled: false }
          kai-scheduler: { install: false, enabled: false }

    - chartName: aif-overlay                    # 2. serving graph, inline manifests
      chartRepo: aif-builtin
      chartVersion: 1.0.0
      targetNamespace: token-factory
      releaseName: token-factory-graph
      dependsOn:
        - dynamo-platform-enterprise            # wait for the operator and its CRDs
      kustomize:
        dir: overlay
        files:
          overlay/kustomization.yaml: |         # lists the two files below
          overlay/model-cache-pvc.yaml: |       # 100 Gi PVC on nfs-client
          overlay/dynamo-graph.yaml: |          # the DynamoGraphDeployment
          # ... (full manifests in the file)

    - chartName: litellm                        # 3. governed gateway
      chartRepo: suse-ai-registry
      chartVersion: 1.81.13
      targetNamespace: token-factory
      releaseName: litellm                      # Service name: litellm
      dependsOn:
        - aif-overlay                           # wait for the serving graph
      values:
        # ... image, Postgres, secrets ...
        proxy_config:
          model_list:
            - model_name: qwen3-8b                    # the name clients call
              litellm_params:
                model: openai/Qwen/Qwen3-8B           # Dynamo serves the HF model id
                api_base: http://token-factory-frontend:8000/v1
                api_key: dynamo-has-no-auth           # Dynamo stays internal
                input_cost_per_token: 0.0000001       # $0.10 per 1M input tokens
                output_cost_per_token: 0.0000004      # $0.40 per 1M output tokens
```

The `DynamoGraphDeployment` in the overlay defines the serving graph:

| Component | `type` | Key settings |
| --- | --- | --- |
| `Frontend` | `frontend` | `DYN_ROUTER_MODE=kv`: KV-cache-aware routing instead of round-robin |
| `prefill` | `prefill` | `--disaggregation-mode prefill`, NIXL `kv_producer`, `--kv-events-config` publishes cache events to the router, 1 GPU |
| `decode` | `decode` | `--disaggregation-mode decode`, NIXL `kv_consumer`, 1 GPU |

- **`dependsOn`** lists sibling `chartName`s. Fleet deploys the overlay only once the Dynamo operator is Ready, so the `DynamoGraphDeployment` CRD exists. LiteLLM starts once the graph is Ready.
- **`UCX_TLS=^ib`** is set on both workers. Without it, UCX tries the server's InfiniBand/RDMA adapter for the KV transfer and fails with `ibv_reg_mr … Please set max locked memory (ulimit -l) to 'unlimited'`. Both GPUs are in one server, so NIXL uses CUDA IPC and copy instead.
- **Shared `model-cache` PVC.** Weights download once to `nfs-client`. Both versions use the same PVC name, so a topology upgrade reuses the downloaded weights.
- **No volumes left behind.** `model-cache` belongs to the overlay release, so deleting the workload deletes it. The LiteLLM component carries a small Kustomize patch that sets `persistentVolumeClaimRetentionPolicy: whenDeleted: Delete` on the `litellm-postgresql` StatefulSet, so its database volume goes with it.
- **Image tag `1.7.0`.** Keep the runtime image equal to the platform chart version.
- **One front door.** Clients only talk to LiteLLM. The Dynamo frontend stays `ClusterIP`.
- **Internal pricing.** The per-token costs turn spend into money, so budgets and chargeback work. In production, set them from GPU-hours ÷ tokens per hour.
- **Immutable versions.** The two labels group every version under one entry in the UI. To change anything, publish a new version.

## Install the blueprint

`Blueprint` is a cluster-scoped resource on the Rancher cluster. On LaunchPad that is the same cluster as the workload.

```bash
cd ~/lab1
kubectl apply -f blueprints/dynamo-token-factory-2gpu-1.0.0.yaml
kubectl get blueprints.ai-factory.suse.com | grep token-factory
```

**SUSE AI Factory › Blueprints** now lists **Dynamo Token Factory (2 GPU) 1.0.0** with source **Custom** and three components.

1. Open **SUSE AI Factory › Blueprints › Dynamo Token Factory (2 GPU)** and click **Install**.
2. **Target cluster:** the LaunchPad cluster. **Namespace:** `token-factory`. The Dynamo operator still goes to `dynamo-system`, because per-component `targetNamespace` wins.
3. Keep the default configuration and click **Install**.

The operator creates an `AIWorkload` and three Fleet bundles, deployed in order: **platform → serving graph → LiteLLM**. Watch them come up:

```bash
kubectl -n dynamo-system get pods                       # 1. operator
kubectl get crd dynamographdeployments.nvidia.com       #    its CRD
kubectl -n token-factory get dynamographdeployment      # 2. serving graph
kubectl -n token-factory get pods -w                    # 3. workers, then LiteLLM
```

The first start takes several minutes while about 16 GB of weights download into `model-cache`. Follow it in the prefill log:

```bash
kubectl -n token-factory get pods | grep prefill
kubectl -n token-factory logs -f <prefill-pod-name> --tail=20
```

Expected pods once ready (names vary slightly between Dynamo versions):

```
token-factory-frontend-xxxxx    1/1   Running
token-factory-prefill-xxxxx     1/1   Running
token-factory-decode-xxxxx      1/1   Running
litellm-xxxxx                   1/1   Running
litellm-postgresql-0            1/1   Running
```

**Checkpoint:** the workload shows **Active** on **SUSE AI Factory › Workloads**, and `nvidia-smi` shows a vLLM process on each GPU using about 40 GB.

## Verify the serving path

### Call Dynamo directly

```bash
kubectl -n token-factory port-forward svc/token-factory-frontend 8000:8000 &

curl -s localhost:8000/v1/models | jq
curl -s localhost:8000/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "Qwen/Qwen3-8B",
  "messages": [{"role":"user","content":"/no_think In one sentence, what is disaggregated serving?"}],
  "max_tokens": 100
}' | jq '.choices[0].message.content, .usage'
```

`/no_think` turns off Qwen3's reasoning trace, so answers are shorter.

### Publish the gateway on your LaunchPad hostname and call it

Clients reach the factory only through LiteLLM; the Dynamo frontend stays internal. You use the gateway in two ways:

| From | Address | Used for |
| --- | --- | --- |
| The server's terminal | `http://<litellm ClusterIP>:4000`, saved as `$BASE` | Every API call in this lab |
| Your browser | `https://<id>-in-k8s-litellm.apps.launchpad.nvidia.com` | The LiteLLM Admin UI, behind LaunchPad sign-in |

#### From the server's terminal

The server can reach Kubernetes Service addresses directly, so the API calls need no port-forward and no keys cross the internet.

```bash
export BASE=http://$(kubectl -n token-factory get svc litellm -o jsonpath='{.spec.clusterIP}'):4000
curl -s ${BASE}/health/liveliness; echo      # expect "I'm alive!"

export MASTER_KEY=$(kubectl -n token-factory get secret litellm-credentials \
  -o jsonpath='{.data.PROXY_MASTER_KEY}' | base64 -d)

curl -s ${BASE}/v1/chat/completions \
  -H "Authorization: Bearer $MASTER_KEY" -H 'Content-Type: application/json' -d '{
  "model": "qwen3-8b",
  "messages": [{"role":"user","content":"/no_think Say hello from the token factory."}]
}' | jq '.choices[0].message.content, .usage'
```

[Govern API access](03-govern.md) and [Measure and compare](04-measure.md) use `$BASE`. If you open a new terminal, export `BASE` and `MASTER_KEY` again.

#### From your browser

**Use the hostname from your own LaunchPad instance.** Open your instance page in LaunchPad and copy its app hostname for LiteLLM. It looks like `<id>-in-k8s-litellm.apps.launchpad.nvidia.com`, and every instance has a different one. Publish the `litellm` Service on it with a Traefik Ingress:

```bash
export HOST=<id>-in-k8s-litellm.apps.launchpad.nvidia.com   # <id> from your LaunchPad instance page
kubectl get ingressclass                     # expect: traefik

kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: litellm
  namespace: token-factory
spec:
  ingressClassName: traefik
  rules:
  - host: ${HOST}
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: litellm
            port:
              number: 4000
EOF

kubectl -n token-factory get ingress litellm
```

Open `https://<your-host>/ui` in your browser. LaunchPad asks you to sign in, then shows the LiteLLM login; use `UI_USERNAME` and `UI_PASSWORD`.

- LaunchPad's edge proxy terminates HTTPS and forwards plain HTTP to Traefik. Traefik forwards to the `litellm` Service on port 4000 inside the cluster, so port 4000 never has to be reachable from outside.
- A `curl` to the hostname without a LaunchPad session returns a `302 Found` page that redirects to `auth.apps.launchpad.nvidia.com`. That is expected: the hostname is for signed-in browsers. Use `$BASE` from the terminal.
- A Traefik `404 page not found` after signing in means the Ingress `host` does not match. Check that you copied your own instance's hostname.

**Checkpoint:** both calls return a completion and a `usage` block with prompt, completion and total tokens.

**Checkpoint:** both API calls return a completion and token usage. Continue to [Govern API access](03-govern.md).
