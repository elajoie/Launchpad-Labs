# 4. Measure and compare

Token factories serve many requests with the same long prefix: a system prompt, a RAG document, a chat history. When the prefix is already in the prefill worker's KV cache, it is not recomputed, so time to first token (TTFT) drops.

## Run the same load twice

Save this script as `~/lab1/ttft.py`. It sends 64 streaming requests, 16 at a time, with a system prompt of about 1,200 tokens, and reports TTFT. In `unique` mode each prompt starts with a random session id, which defeats the cache. In `shared` mode every prompt starts identically.

```python
import json, os, sys, time, uuid, statistics, urllib.request
from concurrent.futures import ThreadPoolExecutor

URL = os.environ["BASE"] + "/v1/chat/completions"
KEY = os.environ["KEY_A"]
SHARED = "You are the ACME support assistant. " + "Policy clause. " * 600
mode = sys.argv[1]  # unique | shared

def one(i):
    system = SHARED if mode == "shared" else f"Session {uuid.uuid4()}. " + SHARED
    body = json.dumps({"model": "qwen3-8b", "max_tokens": 64, "stream": True,
        "messages": [{"role": "system", "content": system},
                     {"role": "user", "content": f"/no_think Question {i}: summarize clause {i}."}]}).encode()
    req = urllib.request.Request(URL, body, {"Authorization": f"Bearer {KEY}",
                                             "Content-Type": "application/json"})
    t0 = time.time()
    with urllib.request.urlopen(req) as r:
        for line in r:
            if line.startswith(b"data:") and b'"content"' in line:
                return time.time() - t0
    return time.time() - t0

t0 = time.time()
with ThreadPoolExecutor(16) as ex:
    ttft = sorted(ex.map(one, range(64)))
print(f"{mode:7s} wall {time.time() - t0:5.1f} s   TTFT p50 {statistics.median(ttft) * 1000:6.0f} ms   p90 {ttft[57] * 1000:6.0f} ms")
```

```bash
export KEY_A BASE
python3 ~/lab1/ttft.py unique
python3 ~/lab1/ttft.py shared
```

The `shared` run should show a clearly lower TTFT and wall time. Exact numbers depend on the image and load, so record yours.

## Look behind the numbers

```bash
# vLLM reports its prefix-cache hit rate in the worker log (wording varies by version)
kubectl -n token-factory logs <prefill-pod-name> --tail=200 | grep -i 'prefix cache'

# Frontend metrics: request counts, TTFT and inter-token latency
curl -s localhost:8000/metrics | grep -E '^dynamo_frontend' | head -30

# GPU utilisation: the prefill GPU works hard on unique prompts, much less on shared ones
kubectl get --raw /api/v1/namespaces/nvidia-gpu-operator/services/nvidia-dcgm-exporter:9400/proxy/metrics \
  | grep DCGM_FI_DEV_GPU_UTIL
```

**What to notice:** with one prefill worker, every request goes to the same place, so the KV router has nothing to choose. The gain you measured comes from cache reuse inside that worker. Routing matters once several workers hold different caches, which the optional step below shows.

**Checkpoint:** you have TTFT numbers for both runs, and the prefill log shows a higher prefix-cache hit rate after the `shared` run.

## Optional: publish version 1.1.0 with KV-aware routing

Version 1.1.0 changes the serving topology on the same two GPUs: two **aggregated** workers, each doing prefill and decode, with the KV router choosing between them. Blueprints are immutable, so a topology change is a new version. In `blueprints/dynamo-token-factory-2gpu-1.1.0.yaml`, the overlay's `DynamoGraphDeployment` changes: the `prefill` and `decode` components become one `worker` component.

Dynamo does not allow changing a graph's component topology in place, so 1.1.0 names its graph `token-factory-agg`. The upgrade deletes the `token-factory` graph and creates the new one, and LiteLLM's route moves to the new frontend Service, `token-factory-agg-frontend`. Serving pauses for a few minutes while the GPUs move to the new workers.

```yaml
              - name: worker
                type: worker
                replicas: 2                # GPU 0 + GPU 1
                # args: --model Qwen/Qwen3-8B --max-model-len 32768
                #       --kv-events-config {...}   (no --disaggregation-mode, no NIXL)
                # env:  UCX_TLS=^ib
                # limits: nvidia.com/gpu: 1
```

The `worker` type and flags follow upstream `examples/backends/vllm/deploy/agg_router.yaml`; check that file for your Dynamo version before publishing.

1. Register the new version. It already has the database password you set in [Deploy the factory](02-deploy.md):
    ```bash
    kubectl apply -f ~/lab1/blueprints/dynamo-token-factory-2gpu-1.1.0.yaml
    ```
2. Upgrade the running workload. Registering 1.1.0 only makes it available; the workload stays on 1.0.0 until you change its version. On **SUSE AI Factory › Workloads**, upgrade the token factory workload to **1.1.0**, or from the terminal:
    ```bash
    kubectl get aiworkloads.ai-factory.suse.com -A \
      -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,VERSION:.spec.source.blueprint.version
    kubectl -n <namespace> patch aiworkloads.ai-factory.suse.com <name> --type merge \
      -p '{"spec":{"source":{"blueprint":{"version":"1.1.0"}}}}'
    ```
    The `token-factory` graph and its prefill and decode pods go away, and `token-factory-agg` starts two workers. Weights load from `model-cache`, so nothing downloads again.
3. Watch the change:
    ```bash
    kubectl -n token-factory get pods -w | grep -E 'worker|prefill|decode'
    ```
4. Rerun both tests from *Run the same load twice*, then check routing decisions in the frontend log:
    ```bash
    kubectl -n token-factory get dynamographdeployment          # only token-factory-agg
    kubectl -n token-factory logs <frontend-pod-name> --tail=100 | grep -i -E 'route|overlap|kv'
    ```

For Dynamo metrics after the upgrade, port-forward the new Service: `kubectl -n token-factory port-forward svc/token-factory-agg-frontend 8000:8000 &`.

In the `shared` run, the router sends requests to the worker that already holds the prefix. Compare TTFT and wall time with the disaggregated version, and note which topology suits short chat prompts on PCIe L40S.

**Checkpoint:** two `worker` pods on two GPUs, the workload on version 1.1.0, and the virtual keys from [Govern API access](03-govern.md) still working. LiteLLM's teams and keys live in its database, so a blueprint upgrade does not touch them.

Finish with [Operate and clean up](05-operate.md).
