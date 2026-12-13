# Lab 1 QA runbook: token factory

Raw steps for QA. Run in order in the LaunchPad System Console. `UI:` lines are clicks in Rancher. `Expect:` lines are the pass condition.

## 0. Inputs

```bash
export HF_TOKEN_VALUE='hf_xxxxxxxxxxxxxxxxxxxxxxxx'
export UI_PASSWORD_VALUE='<choose-a-strong-password>'
export HOST='<id>-in-k8s-litellm.apps.launchpad.nvidia.com'
export LAB_BRANCH=lab2-runai     # branch under test; main after merge
```

## 1. Rancher first login

```bash
kubectl -n cattle-system get secret bootstrap-secret -o jsonpath='{.data.bootstrapPassword}' | base64 --decode; echo
```

- UI: open the Rancher link from the overview page, log in as `admin` with that password, set a new password.

## 2. Bring your own token

- UI: **local › Storage › Secrets › Create › Opaque**, namespace `aif-operator`, name `customer-application-collection`, keys `user` and `token`.
- UI: **SUSE AI Factory › Settings › SUSE Application Collection** › select `customer-application-collection`, keys `user` / `token` › **Test** › **Apply**.
- UI: **SUSE AI Factory › Apps › SUSE AI Library › Refresh**.
- UI: **local › Storage › Secrets › Create › Registry**, namespace `cert-manager`, name `application-collection`, registry `dp.apps.rancher.io`, same user and token.

## 3. Platform checks

```bash
nvidia-smi --query-gpu=index,name,memory.total --format=csv
kubectl get nodes
kubectl get nodes -o json | jq '.items[].status.allocatable["nvidia.com/gpu"]'
kubectl -n nvidia-gpu-operator get pods
kubectl get storageclass
helm list -A | grep -i aif
kubectl get crd blueprints.ai-factory.suse.com
df -h /var/lib/rancher
```

- Expect: 2 × L40S, 1 Ready node, allocatable GPUs `2`, GPU Operator pods Running, `nfs-client` StorageClass, aif chart `2.5.0`, Blueprint CRD present.

## 4. Registry credentials

```bash
cat > ~/aif.yaml <<'EOF'
credentials:
  applicationCollection:
    username: "<application-collection-user>"
    password: "<application-collection-access-token>"
  nvidia:
    username: "$oauthtoken"
    password: "<ngc-api-key>"
  suseRegistry:
    username: "regcode"
    password: "<suse-ai-registration-code>"
EOF
chmod 600 ~/aif.yaml

helm upgrade aif-operator oci://ghcr.io/suse/chart/aif-operator:2.5.0 \
  --namespace aif-operator --create-namespace \
  --reuse-values -f ~/aif.yaml
kubectl -n aif-operator rollout status deploy -l app.kubernetes.io/name=aif-operator
helm list -n aif-operator
rm ~/aif.yaml
```

- Expect: `helm list` shows chart `aif-operator-2.5.0`.
- UI: **SUSE AI Factory › Settings**. Expect: NGC and Application Collection credentials set.

## 5. Namespace and Secrets

```bash
kubectl create namespace token-factory
kubectl -n token-factory create secret generic hf-token-secret \
  --from-literal=HF_TOKEN="$HF_TOKEN_VALUE"
kubectl -n token-factory create secret generic litellm-credentials \
  --from-literal=PROXY_MASTER_KEY="sk-$(openssl rand -hex 24)" \
  --from-literal=LITELLM_SALT_KEY="sk-$(openssl rand -hex 24)" \
  --from-literal=UI_USERNAME=admin \
  --from-literal=UI_PASSWORD="$UI_PASSWORD_VALUE"
kubectl -n token-factory get secrets
```

- Expect: `hf-token-secret` and `litellm-credentials` listed.

## 6. Lab files

```bash
command -v git >/dev/null || sudo zypper --non-interactive install git-core
git clone -b "$LAB_BRANCH" https://github.com/elajoie/Launchpad-Labs.git ~/launchpad-labs
git -C ~/launchpad-labs branch --show-current
git -C ~/launchpad-labs rev-parse --short HEAD
cp -r ~/launchpad-labs/lab1-token-factory ~/lab1
cd ~/lab1 && ls blueprints
DB_PASSWORD=$(openssl rand -hex 24)
sed -i "s/ChangeMe-litellm-db-password/$DB_PASSWORD/g" blueprints/dynamo-token-factory-2gpu-*.yaml
unset DB_PASSWORD
grep -c ChangeMe blueprints/*.yaml
grep -n -A1 'imagePullSecrets' blueprints/*.yaml
```

- Expect: branch `$LAB_BRANCH`; two blueprint files; `grep -c ChangeMe` prints `0` for both; LiteLLM `imagePullSecrets: []` in both.

## 7. Install blueprint 1.0.0

```bash
cd ~/lab1
kubectl apply -f blueprints/dynamo-token-factory-2gpu-1.0.0.yaml
kubectl get blueprints.ai-factory.suse.com | grep token-factory
```

- UI: **SUSE AI Factory › Blueprints › Dynamo Token Factory (2 GPU)** › **Install** › cluster: LaunchPad cluster, namespace `token-factory` › defaults › **Install**.

```bash
kubectl -n dynamo-system get pods
kubectl get crd dynamographdeployments.nvidia.com
kubectl -n token-factory get dynamographdeployment
kubectl -n token-factory get pods -w
```

- Expect: Running `token-factory-frontend`, `token-factory-prefill`, `token-factory-decode`, `litellm`, `litellm-postgresql-0`.

```bash
kubectl -n token-factory get pod litellm-postgresql-0 -o jsonpath='{.spec.imagePullSecrets}{"\n"}'
```

- Expect: `suse-ai-pull-combined`.

```bash
kubectl -n token-factory get statefulset litellm-postgresql -o jsonpath='{.spec.persistentVolumeClaimRetentionPolicy}{"\n"}'
```

- Expect: `{"whenDeleted":"Delete","whenScaled":"Retain"}`.
- UI: **SUSE AI Factory › Workloads**. Expect: **Active**.

```bash
nvidia-smi
```

- Expect: one vLLM process on each GPU.

## 8. Dynamo direct

```bash
kubectl -n token-factory port-forward svc/token-factory-frontend 8000:8000 &
curl -s localhost:8000/v1/models | jq
curl -s localhost:8000/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "Qwen/Qwen3-8B",
  "messages": [{"role":"user","content":"/no_think In one sentence, what is disaggregated serving?"}],
  "max_tokens": 100
}' | jq '.choices[0].message.content, .usage'
```

- Expect: model `Qwen/Qwen3-8B`; a completion and a `usage` block.

## 9. Gateway from the terminal

```bash
export BASE=http://$(kubectl -n token-factory get svc litellm -o jsonpath='{.spec.clusterIP}'):4000
curl -s ${BASE}/health/liveliness; echo
export MASTER_KEY=$(kubectl -n token-factory get secret litellm-credentials \
  -o jsonpath='{.data.PROXY_MASTER_KEY}' | base64 -d)
curl -s ${BASE}/v1/chat/completions \
  -H "Authorization: Bearer $MASTER_KEY" -H 'Content-Type: application/json' -d '{
  "model": "qwen3-8b",
  "messages": [{"role":"user","content":"/no_think Say hello from the token factory."}]
}' | jq '.choices[0].message.content, .usage'
```

- Expect: `"I'm alive!"`; a completion and a `usage` block.

## 10. Gateway from the browser

```bash
kubectl get ingressclass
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

- UI (browser): open `https://$HOST/ui` › LaunchPad sign-in › LiteLLM login as `admin` / `$UI_PASSWORD_VALUE`.
- Expect: LiteLLM Admin UI loads.

## 11. Teams and keys

```bash
cd ~
curl -s ${BASE}/team/new -H "Authorization: Bearer $MASTER_KEY" \
  -H 'Content-Type: application/json' -d '{
  "team_alias": "support-chatbot", "models": ["qwen3-8b"],
  "max_budget": 100, "budget_duration": "30d",
  "tpm_limit": 2000000, "rpm_limit": 600
}' | tee team-a.json | jq '.team_id'
curl -s ${BASE}/team/new -H "Authorization: Bearer $MASTER_KEY" \
  -H 'Content-Type: application/json' -d '{
  "team_alias": "data-science-sandbox", "models": ["qwen3-8b"],
  "max_budget": 5, "budget_duration": "30d",
  "tpm_limit": 20000, "rpm_limit": 10
}' | tee team-b.json | jq '.team_id'

export KEY_A=$(curl -s ${BASE}/key/generate -H "Authorization: Bearer $MASTER_KEY" \
  -H 'Content-Type: application/json' \
  -d "{\"team_id\": \"$(jq -r .team_id team-a.json)\", \"key_alias\": \"chatbot-prod\"}" | jq -r .key)
export KEY_B=$(curl -s ${BASE}/key/generate -H "Authorization: Bearer $MASTER_KEY" \
  -H 'Content-Type: application/json' \
  -d "{\"team_id\": \"$(jq -r .team_id team-b.json)\", \"key_alias\": \"ds-notebook\"}" | jq -r .key)
echo "A=$KEY_A"; echo "B=$KEY_B"
```

- Expect: two team IDs; two keys starting `sk-`.

## 12. Rate limit

```bash
for i in $(seq 1 20); do
  curl -s -o /dev/null -w '%{http_code} ' ${BASE}/v1/chat/completions \
    -H "Authorization: Bearer $KEY_B" -H 'Content-Type: application/json' \
    -d '{"model":"qwen3-8b","messages":[{"role":"user","content":"/no_think hi"}],"max_tokens":5}'
done; echo
```

- Expect: `200` codes, then `429`.

## 13. Meter

```bash
curl -s "${BASE}/key/info?key=$KEY_B" -H "Authorization: Bearer $MASTER_KEY" \
  | jq '.info | {key_alias, spend, max_budget, tpm_limit, rpm_limit}'
curl -s "${BASE}/team/info?team_id=$(jq -r .team_id team-b.json)" \
  -H "Authorization: Bearer $MASTER_KEY" | jq '.team_info | {team_alias, spend, max_budget}'
curl -s "${BASE}/spend/logs" -H "Authorization: Bearer $MASTER_KEY" \
  | jq '.[0:5][] | {model, prompt_tokens, completion_tokens, spend}'
```

- Expect: Team B `spend` greater than 0; spend log rows with token counts.

## 14. TTFT measurement

```bash
cat > ~/lab1/ttft.py <<'EOF'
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
EOF
export KEY_A BASE
python3 ~/lab1/ttft.py unique
python3 ~/lab1/ttft.py shared
```

- Expect: both runs finish; `shared` TTFT p50 lower than `unique`.

## 15. Metrics

```bash
PREFILL=$(kubectl -n token-factory get pods -o name | grep prefill | head -1)
kubectl -n token-factory logs $PREFILL --tail=200 | grep -i 'prefix cache'
curl -s localhost:8000/metrics | grep -E '^dynamo_frontend' | head -30
kubectl get --raw /api/v1/namespaces/nvidia-gpu-operator/services/nvidia-dcgm-exporter:9400/proxy/metrics \
  | grep DCGM_FI_DEV_GPU_UTIL
```

- Expect: prefix-cache lines; `dynamo_frontend` metrics; one `DCGM_FI_DEV_GPU_UTIL` line per GPU.

## 16. Optional: upgrade to 1.1.0

```bash
kubectl apply -f ~/lab1/blueprints/dynamo-token-factory-2gpu-1.1.0.yaml
kubectl get blueprints.ai-factory.suse.com | grep token-factory
kubectl get aiworkloads.ai-factory.suse.com -A \
  -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,BLUEPRINT:.spec.source.blueprint.name,VERSION:.spec.source.blueprint.version
export WL_NS=<namespace> WL=<name>      # the dynamo-token-factory-2gpu row
```

- Expect: both `1-0-0` and `1-1-0` Blueprints; the workload on `1.0.0`.
- UI: **SUSE AI Factory › Workloads** › token factory workload › upgrade to **1.1.0**. Or from the terminal:

```bash
kubectl -n $WL_NS patch aiworkloads.ai-factory.suse.com $WL --type merge \
  -p '{"spec":{"source":{"blueprint":{"version":"1.1.0"}}}}'
kubectl -n $WL_NS get aiworkloads.ai-factory.suse.com $WL -o jsonpath='{.spec.source.blueprint.version}{"\n"}'
kubectl -n token-factory get dynamographdeployment
kubectl -n token-factory get dynamographdeployment token-factory-agg -o jsonpath='{.spec.components[*].name}{"\n"}'
kubectl -n token-factory get pods -w | grep -E 'worker|prefill|decode'
python3 ~/lab1/ttft.py unique
python3 ~/lab1/ttft.py shared
FRONTEND=$(kubectl -n token-factory get pods -o name | grep frontend | head -1)
kubectl -n token-factory logs $FRONTEND --tail=100 | grep -i -E 'route|overlap|kv'
curl -s ${BASE}/v1/models -H "Authorization: Bearer $KEY_A" | jq
kill %1 2>/dev/null; kubectl -n token-factory port-forward svc/token-factory-agg-frontend 8000:8000 &
curl -s localhost:8000/v1/models | jq
```

- Expect: workload version `1.1.0`; only DynamoGraphDeployment `token-factory-agg`, components `Frontend worker`; two `worker` pods, no prefill/decode pods; `KEY_A` still works.

## 17. Cleanup

- UI: **SUSE AI Factory › Workloads** › delete the token factory workload.

```bash
kill %1 2>/dev/null
kubectl -n token-factory get pvc
kubectl get pv | grep token-factory
kubectl get storageclass nfs-client -o jsonpath='{.reclaimPolicy}'; echo
kubectl delete namespace token-factory
kubectl delete namespace dynamo-system --ignore-not-found
kubectl delete blueprint dynamo-token-factory-2gpu-1-0-0 dynamo-token-factory-2gpu-1-1-0 --ignore-not-found
rm -rf ~/lab1 ~/launchpad-labs ~/team-a.json ~/team-b.json
```

- Expect: after the workload delete, `get pvc` shows `No resources found`; no `token-factory` PersistentVolumes (with `reclaimPolicy` `Delete`); namespaces gone; no Blueprints named `dynamo-token-factory-2gpu-*`.
