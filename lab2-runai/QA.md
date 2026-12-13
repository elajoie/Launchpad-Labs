# Lab 2 QA runbook: NVIDIA Run:ai

Raw steps for QA. Run in order in the LaunchPad System Console. `UI:` lines are clicks in Rancher or the Run:ai UI. `Expect:` lines are the pass condition.

## 0. Preconditions

- NGC API key entitled to Run:ai set in **SUSE AI Factory › Settings**.
- Application Collection credentials set (Lab 1 QA steps 1–2 and 4).
- Lab 1 workload removed, or a fresh reservation.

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

- If the aif chart is `2.4.x`: run Lab 1 QA step 4 first.
- Expect: ≥ 20 CPU, ≥ 32 Gi memory, ≥ 160 GB disk, GPUs ≥ 1, a `(default)` StorageClass, an IngressClass, cert-manager CRD present, GPU Operator Running, aif chart `2.5.0` or later.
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

- UI: create project `lab`, GPU quota `1`.

```bash
kubectl get ns | grep runai-
```

- Expect: namespace `runai-lab`.

## 9. GPU job

```bash
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: gpu-check
  namespace: runai-lab
spec:
  schedulerName: runai-scheduler
  restartPolicy: Never
  containers:
  - name: cuda
    image: nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04
    command: ["sh", "-c", "nvidia-smi && sleep 300"]
    resources:
      limits:
        nvidia.com/gpu: 1
EOF
kubectl -n runai-lab get pod gpu-check -w
kubectl -n runai-lab logs gpu-check
```

- Expect: pod `Running`; log shows one NVIDIA L40S.
- UI: project `lab`. Expect: workload listed against the quota.

## 10. Over-quota

```bash
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: gpu-check-2
  namespace: runai-lab
spec:
  schedulerName: runai-scheduler
  restartPolicy: Never
  containers:
  - name: cuda
    image: nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04
    command: ["sh", "-c", "nvidia-smi && sleep 300"]
    resources:
      limits:
        nvidia.com/gpu: 1
EOF
kubectl -n runai-lab get pods -o wide
kubectl -n runai-lab delete pod gpu-check gpu-check-2 --ignore-not-found
```

- Expect: `gpu-check-2` Running on the second GPU while `gpu-check` runs (over quota); both visible in the Run:ai UI.

## 11. Cleanup

- UI: **SUSE AI Factory › Workloads** › delete the NVIDIA RunAI workload.

```bash
kubectl delete namespace runai-lab runai runai-backend --ignore-not-found
kubectl delete crd clusters.run.ai
```

- Expect: namespaces and CRD gone.
