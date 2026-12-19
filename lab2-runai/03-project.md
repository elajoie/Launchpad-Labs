# 3. Project

Run:ai hands out GPUs through **projects**. A project belongs to a department, has a GPU quota it is guaranteed, and maps to one Kubernetes namespace. Every workload and every asset in the next chapters lives in the project you create here.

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

In the Run:ai UI, open the clusters view. The cluster that the registrar created shows **Connected**. If it shows Disconnected or is missing, check `runai-install-info` and the registrar's `lastError` (chapter 7).

From the terminal you can also check the Run:ai Cluster object:

```bash
kubectl get clusters.run.ai -A
```

## Create the project

1. Open **Organization › Projects** and click **+NEW PROJECT**.
2. **Scope:** the default department of your cluster.
3. **Name:** `lab`. Keep the default namespace: Run:ai creates `runai-lab`.
4. Click **CREATE PROJECT & CONTINUE**.
5. **GPU quota:** enter `1` for the default node pool, then **SAVE & CONTINUE**.
6. **Over-quota:** leave **Allow workloads to exceed the project's quota** on, then **SAVE & CONTINUE** until the project is created.

Check the namespace:

```bash
kubectl get ns runai-lab --show-labels
```

**What the quota means.** The project is guaranteed one GPU. The server has two, so with over-quota on, a second workload in `lab` can also run on the idle GPU. Run:ai can then preempt it when another project needs its guaranteed share. Run:ai gives interactive workspaces, like the one in chapter 6, a higher priority that is not preempted, so by default they run only within the project's quota.

**Checkpoint:** you are logged in with your own password, the cluster is Connected, and project `lab` exists with namespace `runai-lab`. Continue to [Credential](04-credential.md).
