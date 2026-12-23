# Lab 2 QA runbook: NVIDIA Run:ai and LoRA fine-tuning

Raw steps for QA. Run in order in the LaunchPad System Console. `UI:` lines are clicks in Rancher or the Run:ai UI. `Expect:` lines are the pass condition.

## 0. Preconditions

```bash
export HF_TOKEN_VALUE='hf_xxx'          # Hugging Face read token
export LAB_BRANCH=main             # Git revision for the data source; set a branch name to test unmerged changes
```

- NGC API key entitled to Run:ai set in **SUSE AI Factory › Settings**.
- Application Collection credentials set (Lab 1 QA steps 1–2 and 4).
- Lab 1 workload removed, or a fresh reservation.
- GPU driver 580 or later: `kubectl -n nvidia-gpu-operator exec ds/nvidia-driver-daemonset -- nvidia-smi --query-gpu=driver_version --format=csv` (or `nvidia-smi` on the host).

## 1. Platform checks

```bash
kubectl get nodes -o custom-columns=NAME:.metadata.name,CPU:.status.allocatable.cpu,MEM:.status.allocatable.memory,DISK:.status.capacity.ephemeral-storage
kubectl get nodes -o json | jq '.items[].status.allocatable["nvidia.com/gpu"]'
kubectl get storageclass
kubectl get ingressclass
kubectl get crd certificates.cert-manager.io
kubectl get crd prometheuses.monitoring.coreos.com
kubectl -n nvidia-gpu-operator get pods | head -5
kubectl -n aif-operator get deployments -L helm.sh/chart
```

- Expect: ≥ 20 CPU, ≥ 32 Gi memory, ≥ 160 GB disk, GPUs ≥ 1, a `(default)` StorageClass, an IngressClass, cert-manager CRD present, GPU Operator Running, aif chart `2.5.0`.
- Record: whether `prometheuses.monitoring.coreos.com` exists.

## 2. GPUs free

```bash
kubectl get pods -A -o json | jq -r '.items[] | select(.spec.containers[].resources.limits["nvidia.com/gpu"]) | "\(.metadata.namespace)/\(.metadata.name)"' | sort -u
```

- Expect: only GPU Operator pods, or nothing.

## 3. Install the NVIDIA RunAI blueprint

- UI: **SUSE AI Factory › Blueprints › NVIDIA RunAI** (source Nvidia, 1.0.0) › **Install** › cluster: LaunchPad cluster.
- UI: **Configuration** › untick `local-path-provisioner`, `cert-manager`, `gpu-operator`; untick `prometheus-operator` only if its CRD exists (step 1).
- UI: keep `aif-overlay`, `control-plane`, `runai-cluster` with defaults › **Install**.

## 4. Preflight

```bash
kubectl -n runai-backend get pods -l app.kubernetes.io/name=runai-preflight
kubectl -n runai-backend get cm runai-preflight-result -o jsonpath='{.data.findings}'; echo
kubectl -n runai-backend describe pod -l app.kubernetes.io/name=runai-preflight | tail -20
```

- Expect: preflight pod Ready; no `fail` findings.

## 5. Control plane

```bash
kubectl -n runai-backend get pods -w
```

- Expect: all `runai-backend` pods Running or Completed.

## 6. Registration and cluster

```bash
kubectl -n runai-backend get ingress runai-backend-ingress
kubectl -n runai-backend get cm runai-install-info -o yaml | grep -E 'domain|clusterName|lastError|lastSuccess|wildcardCertificate'
kubectl -n runai get pods -w
kubectl get clusters.run.ai -A
```

- Expect: ingress has an address; `domain` set, `lastError` empty, `lastSuccess` recent; all `runai` pods Running; a Cluster object.
- UI: **SUSE AI Factory › Workloads**. Expect: NVIDIA RunAI workload **Active**.

## 7. Log in

```bash
kubectl -n runai-backend get cm runai-install-info -o jsonpath='{.data.domain}'; echo
kubectl -n runai-backend get secret runai-backend-gen-tenants-manager \
  -o jsonpath='{.data.ADMIN_PASSWORD}' | base64 -d; echo
```

- UI (browser): open `https://<domain>` › accept certificate warning › log in as `admin@runai.local`.
- UI: change the admin password.
- UI: clusters view. Expect: cluster **Connected**.

## 8. Project

- UI (Run:ai): **Organization › Projects › +NEW PROJECT** › scope: default department › name `lab` › **CREATE PROJECT & CONTINUE** › GPU quota `1` › over-quota on › save.

```bash
kubectl get ns runai-lab
```

- Expect: namespace `runai-lab`.

## 9. Credential

- UI: **Workload manager › Credentials › +NEW CREDENTIAL › Generic secret** › scope project `lab` › name `hf-token` › **New secret** › Key(s) & value(s): `HF_TOKEN` = `$HF_TOKEN_VALUE` › **CREATE CREDENTIAL**.

```bash
kubectl -n runai-lab get secrets
```

- Expect: credential status created; a new Secret in `runai-lab`.

## 10. Data sources

- UI: **Workload manager › Data sources › +NEW DATA SOURCE › Git** › scope `lab` › name `launchpad-labs` › Public › URL `https://github.com/elajoie/Launchpad-Labs.git` › revision `$LAB_BRANCH` › container path `/workspace/launchpad-labs` › **CREATE DATA SOURCE**.
- UI: **+NEW DATA SOURCE › PVC** › scope `lab` › name `lora-work` › New PVC › storage class `nfs-client` › Read-write by one node › 20 GiB › File system › container path `/workspace/work` › **CREATE DATA SOURCE**.

```bash
kubectl -n runai-lab get pvc
```

- Expect: one PVC `Bound`, storage class `nfs-client`.

## 11. Environment and compute resource

- UI: **Workload manager › Environments › +NEW ENVIRONMENT** › scope `lab` › name `pytorch-jupyter` › Custom image `nvcr.io/nvidia/pytorch:26.11-py3` › pull if not present › Standard › Workspace › tool Jupyter, External URL, Auto generate, port `8888` › command `jupyter` › arguments:

```text
lab --ip=0.0.0.0 --port=8888 --no-browser --allow-root --ServerApp.base_url=/${RUNAI_PROJECT}/${RUNAI_JOB_NAME} --ServerApp.token='' --ServerApp.allow_origin='*' --ServerApp.root_dir=/workspace
```

- UI: env vars `HF_TOKEN` = Credentials › `hf-token` › key `HF_TOKEN`; `HF_HOME` = Custom › `/workspace/work/hf-cache` › UID/GID From the image › **CREATE ENVIRONMENT**.
- UI: **Workload manager › Compute resources › +NEW COMPUTE RESOURCE** › scope `lab` › name `l40s-1` › 1 GPU device › CPU request 4 › memory request 16 GB › create.

## 12. Workspace

- UI: **Workload manager › Workloads › +NEW WORKLOAD › Workspace** › project `lab` › Start from scratch › name `lora-lab` › environment `pytorch-jupyter` › compute `l40s-1` › data sources `launchpad-labs`, `lora-work` › **CREATE WORKSPACE**.

```bash
kubectl -n runai-lab get pods -w
POD=$(kubectl -n runai-lab get pods -o name | grep lora-lab | head -1); echo $POD
kubectl -n runai-lab get $POD -o jsonpath='{.spec.schedulerName}{"\n"}'
kubectl -n runai-lab exec $POD -- sh -c 'echo HF_TOKEN set: ${HF_TOKEN:+yes}; echo HF_HOME=$HF_HOME; nvidia-smi -L'
kubectl -n runai-lab logs $POD | grep -i "is running at"
kubectl -n runai-lab exec $POD -- sh -c 'find /workspace/launchpad-labs -name lora-finetune.ipynb'
```

- Expect: pod Running; scheduler `runai-scheduler`; `HF_TOKEN set: yes`; `HF_HOME=/workspace/work/hf-cache`; one L40S; Jupyter running; notebook found.
- UI: workload `lora-lab` › **CONNECT › Jupyter**. Expect: JupyterLab at `https://<domain>/lab/lora-lab/`.

## 13. Notebook

```bash
kubectl -n runai-lab exec $POD -- sh -c 'cp -r "$(dirname "$(find /workspace/launchpad-labs -name lora-finetune.ipynb | head -1)")" /workspace/work/notebooks && ls /workspace/work/notebooks/data'
kubectl -n runai-lab exec $POD -- sh -c 'cd /workspace/work/notebooks && jupyter nbconvert --to notebook --execute --ExecutePreprocessor.timeout=1800 lora-finetune.ipynb --output qa-executed.ipynb'
kubectl -n runai-lab exec $POD -- python3 -c '
import json
nb = json.load(open("/workspace/work/notebooks/qa-executed.ipynb"))
for c in nb["cells"]:
    for o in c.get("outputs", []):
        t = "".join(o.get("text", ""))
        if any(k in t for k in ("Base model,", "base  LoRA", "all three", "Trained in", "Peak GPU", "MiB  adapter", "trainable params")):
            print(t.strip()[:800]); print("---")
'
kubectl -n runai-lab exec $POD -- ls -la /workspace/work/adapters/triage-lora
```

- Expect: `triage-train.jsonl`, `triage-eval.jsonl`; nbconvert exits 0; scores table printed with LoRA `all three` well above base; `adapter_model.safetensors` present (tens of MiB).
- UI (optional): open `work/notebooks/lora-finetune.ipynb` in JupyterLab and run cells interactively.

## 13b. Optional: runapy

- UI (Run:ai): **Access › Service accounts › +NEW SERVICE ACCOUNT** › name `lab-automation` › **CREATE** › copy client ID and secret › **ADD ACCESS RULES** › role **L1 researcher**, scope project `lab` › **SAVE RULE**.

```bash
export RUNAI_CLIENT_ID='<client id>' RUNAI_CLIENT_SECRET='<client secret>'
kubectl -n runai-backend get secret runai-backend-tls -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/runai-ca.crt
head -1 /tmp/runai-ca.crt
kubectl cp /tmp/runai-ca.crt runai-lab/${POD#pod/}:/workspace/work/runai-ca.crt
DOMAIN=$(kubectl -n runai-backend get cm runai-install-info -o jsonpath='{.data.domain}'); echo $DOMAIN
kubectl -n runai-lab exec $POD -- python3 -c "import ssl, urllib.request as u; print(u.urlopen('https://$DOMAIN', context=ssl.create_default_context(cafile='/workspace/work/runai-ca.crt')).status)"
kubectl -n runai-lab exec $POD -- env RUNAI_URL=https://$DOMAIN RUNAI_CLIENT_ID="$RUNAI_CLIENT_ID" RUNAI_CLIENT_SECRET="$RUNAI_CLIENT_SECRET" \
  sh -c 'cd /workspace/work/notebooks && jupyter nbconvert --to notebook --execute --ExecutePreprocessor.timeout=2400 runapy-automation.ipynb --output qa-runapy-executed.ipynb'
kubectl -n runai-lab exec $POD -- python3 -c '
import json
nb = json.load(open("/workspace/work/notebooks/qa-runapy-executed.ipynb"))
for c in nb["cells"]:
    for o in c.get("outputs", []):
        t = "".join(o.get("text", "")) or o.get("ename", "")
        if t and "pip" not in t.lower(): print(t.strip()[:600]); print("---")
'
kubectl -n runai-lab exec $POD -- ls /workspace/work/adapters
```

- Expect: `-----BEGIN CERTIFICATE-----`; reachability check prints `200`; nbconvert exits 0; output shows project `lab` with GPU quota 1, credential `hf-token`, data sources `launchpad-labs` and `lora-work` with a claim name, `Submitted training lora-train`, phases ending `Completed`, a base/LoRA table, and `Deleted training lora-train`; adapters `triage-lora` and `triage-lora-batch`.
- During the run: `kubectl -n runai-lab get pods -o wide` shows the `lora-train` pod; Run:ai UI shows a Training next to the Workspace.

## 14. Stop and resume

- UI: `lora-lab` › **STOP**.

```bash
kubectl -n runai-lab get pods
```

- Expect: no `lora-lab` pod.
- UI: `lora-lab` › **START** › **CONNECT** › open `work/notebooks/lora-finetune.ipynb` › run section 9 only.
- Expect: section 9 prints one line of JSON without downloading the model again; adapter still in `/workspace/work/adapters/triage-lora`.

## 15. Clean up workload and assets

- UI: **Workloads** › `lora-lab` › **DELETE** (and `lora-train` if still listed).
- UI: **Access › Service accounts** › delete `lab-automation` (if step 13b ran).
- UI: delete environment `pytorch-jupyter`, compute resource `l40s-1`, data sources `launchpad-labs` and `lora-work`, credential `hf-token`.

```bash
kubectl -n runai-lab get pods,secrets,pvc
kubectl -n runai-lab delete pvc --all
```

- UI: **Organization › Projects** › delete `lab`.

```bash
kubectl get ns runai-lab
```

- Expect: no `lora-lab` pod, no `hf-token` Secret, no PVC; namespace gone (delete it if it remains).

## 16. Remove Run:ai

- UI: **SUSE AI Factory › Workloads** › delete the NVIDIA RunAI workload.

```bash
kubectl delete namespace runai-lab runai runai-backend --ignore-not-found
kubectl delete crd clusters.run.ai
```

- Expect: namespaces and CRD gone.
