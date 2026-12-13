# 3. Run a GPU workload

## Log in

Get the Run:ai address and the generated admin password:

```bash
kubectl -n runai-backend get cm runai-install-info -o jsonpath='{.data.domain}'; echo
kubectl -n runai-backend get secret runai-backend-gen-tenants-manager \
  -o jsonpath='{.data.ADMIN_PASSWORD}' | base64 -d; echo
```

Open `https://<domain>` in a browser that can reach the server's IP address, accept the certificate warning (Run:ai uses its own CA), and log in as `admin@runai.local`.

**Change the admin password** in the Run:ai UI right away. Until you do, anyone who can read Secrets in `runai-backend` can read it.

## Confirm the cluster is Connected

In the Run:ai UI, open the clusters view. The cluster that the registrar created shows **Connected**. If it shows Disconnected or is missing, check `runai-install-info` and the registrar's `lastError` (Chapter 4).

From the terminal you can also check the Run:ai Cluster object:

```bash
kubectl get clusters.run.ai -A
```

## Create a project with a GPU quota

Run:ai allocates GPUs to **projects**. In the Run:ai UI, create a project named `lab` with a GPU quota of **1**. Run:ai creates a namespace for it, by default `runai-lab`:

```bash
kubectl get ns | grep runai-
```

## Schedule a GPU job

Submit a workload that needs one GPU through the Run:ai scheduler. Either use the Run:ai UI's new-workload flow (a training workload in project `lab`, image `nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04`, command `sh -c "nvidia-smi && sleep 300"`, 1 GPU), or submit a pod from the terminal:

```bash
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: gpu-check
  namespace: runai-lab
spec:
  schedulerName: runai-scheduler      # let Run:ai schedule it against the project quota
  restartPolicy: Never
  containers:
  - name: cuda
    image: nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04
    command: ["sh", "-c", "nvidia-smi && sleep 300"]   # stays on the GPU for 5 minutes
    resources:
      limits:
        nvidia.com/gpu: 1
EOF

kubectl -n runai-lab get pod gpu-check -w
kubectl -n runai-lab logs gpu-check
```

The log shows one L40S. The pod keeps the GPU for 5 minutes. The workload appears in the Run:ai UI under project `lab`, using its quota.

Now try the quota: while `gpu-check` is still running, apply the same manifest again with the name `gpu-check-2`. With a quota of 1, Run:ai can still place it on an idle GPU as over-quota, but it can be preempted when other projects need their guaranteed share. Watch where each pod lands with `kubectl -n runai-lab get pods -o wide` and in the UI.

Clean up the test pods:

```bash
kubectl -n runai-lab delete pod gpu-check gpu-check-2 --ignore-not-found
```

**Checkpoint:** you logged in with your own password, the cluster is Connected, and a GPU job ran in project `lab`. Finish with [Operate and clean up](04-operate.md).
