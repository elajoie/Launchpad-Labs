# 7. Clean up the environment

Workloads hold GPUs, and assets hold Secrets and storage. Remove them in the reverse order you created them: workload first, then the assets it used, then the project.

## Keep the adapter (optional)

Deleting the PVC data source deletes your trained adapter. To keep it, copy it out to the System Console before you delete the workspace:

```bash
POD=$(kubectl -n runai-lab get pods -o name | grep lora-lab | head -1)
kubectl -n runai-lab exec $POD -- tar -C /workspace/work/adapters -czf - triage-lora > triage-lora.tgz
```

## Remove the runapy leftovers (if you did the optional chapter)

The notebook deletes the `lora-train` training. If it stopped before that cell, delete it in **Workload manager › Workloads**. Then open **Access › Service accounts**, select `lab-automation` and delete it: that revokes its client secret.

## Delete the workspace

In **Workload manager › Workloads**, select `lora-lab` and click **DELETE**. The pod goes away and the GPU returns to the pool:

```bash
kubectl -n runai-lab get pods
```

## Delete the assets

In the Run:ai UI, delete each asset from its table under **Workload manager**:

| Table | Delete |
| --- | --- |
| Environments | `pytorch-jupyter` |
| Compute resources | `l40s-1` |
| Data sources | `launchpad-labs`, `lora-work` |
| Credentials | `hf-token` |

Check that the Secret and the claim are gone from the project namespace:

```bash
kubectl -n runai-lab get secrets,pvc
```

If the claim is still listed, delete it. This permanently deletes the model cache and the adapter:

```bash
kubectl -n runai-lab delete pvc --all
```

If you created the Hugging Face token only for this lab, revoke it at [huggingface.co/settings/tokens](https://huggingface.co/settings/tokens).

## Delete the project

Open **Organization › Projects**, select `lab` and delete it. Then check the namespace:

```bash
kubectl get ns runai-lab
```

If it still exists, delete it: `kubectl delete namespace runai-lab`.

## Diagnose the failing layer

### Install

| Install waits at `aif-overlay` | A preflight check fails | Read `kubectl -n runai-backend get cm runai-preflight-result -o jsonpath='{.data.findings}'` and the preflight pod's events |
| Preflight: too few CPU cores, memory or disk | The server is below NVIDIA's minimum (20 cores, 32 GB, 160 GB) | Use a larger server. For a lab only, an administrator can lower a threshold (below) |
| Preflight: no default StorageClass, no IngressClass, or missing cert-manager or Prometheus Operator CRDs | A prerequisite was unticked but is not on the cluster | Reinstall with that prerequisite ticked, or install it first |
| Two copies of cert-manager, Prometheus Operator or the GPU Operator conflict | A prerequisite the cluster already had was left ticked | Untick it; remove the duplicate release |
| Chart download or image pull fails with `403` from NGC | The NGC key is not entitled to Run:ai | Use a key with the Run:ai entitlement in **SUSE AI Factory › Settings** |
| Registration waits: `Ingress … has no address in its status` | The ingress controller has not published an address for `runai-backend-ingress` | `kubectl -n runai-backend get ingress`; check the default IngressClass and its controller |
| Browser cannot open the Run:ai address | No route from the browser to the node IP, or no public DNS for sslip.io | Use a browser that reaches the node IP; check `dig runai.<node-ip>.sslip.io` |
| `runai-install-info` shows a `lastError` naming a permission set | The registrar's Run:ai grant was refused | Read `lastError` and `grantedRoles`; see the blueprint description on registrar credentials |
| `wildcardCertificate` not ready | The self-signed issuer cannot issue the `*.<domain>` certificate for workload URLs | Registration does not wait for it; only workload URLs need it |

### Workspace and notebook

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Workspace stays **Pending**, events show `Insufficient nvidia.com/gpu` or a quota message | Another workload holds the GPUs, such as Lab 1, or the project's GPU quota is 0 | Free the GPUs (chapter 2); set the quota of `lab` to 1 |
| Pod stays in `ContainerCreating` for many minutes | The 10 GB NGC image is still pulling | `kubectl -n runai-lab describe $POD` shows the pull; wait |
| `ErrImagePull` for `nvcr.io/nvidia/pytorch` | No egress to `nvcr.io`, or a typo in the tag | Check the image URL in the environment; the image is public and needs no credential |
| **CONNECT** opens a page with `404` | Jupyter's base URL does not match Run:ai's route | Path-based routing needs `--ServerApp.base_url=/${RUNAI_PROJECT}/${RUNAI_JOB_NAME}`. If your cluster uses host-based routing, remove that argument |
| **CONNECT** shows `502` or `503` | Jupyter has not started yet | Wait for the pod to be Running and the log line `is running at` |
| `find` returns nothing under `/workspace/launchpad-labs` | The Git revision has no notebook, or the clone failed | Check the data source's revision; `kubectl -n runai-lab describe $POD` and the pod's init container logs |
| `%pip install` fails with a resolution error | The NGC pip constraints file, or no egress to `pypi.org` | The notebook clears `PIP_CONSTRAINT` for this install; check egress |
| Model download fails with `401` or `403` | `HF_TOKEN` missing or invalid, or a gated model without accepted terms | `kubectl -n runai-lab exec $POD -- sh -c 'echo ${HF_TOKEN:+set}'`; fix the `hf-token` credential, then stop and start the workspace |
| `CUDA driver version is insufficient` | GPU driver older than 580 | Use an older NGC PyTorch tag that matches your driver, such as `25.03-py3` (CUDA 12.8, driver 570) |
| The adapter is gone after a restart | It was saved outside `/workspace/work` | Save to the work volume; everything else in the container is reset |

### Lower a preflight threshold (lab only)

At install time, in **Configuration › aif-overlay › Advanced › Kustomize overlay**, add a patch. This example lowers the CPU minimum to 16 cores:

```yaml
patches:
  - target: {kind: Deployment, name: runai-preflight}
    patch: |
      apiVersion: apps/v1
      kind: Deployment
      metadata: {name: runai-preflight, namespace: runai-backend}
      spec:
        template:
          spec:
            containers:
              - name: preflight
                env:
                  - {name: PREFLIGHT_MIN_CORES, value: "16"}
```

`PREFLIGHT_MIN_MEMORY_GB` and `PREFLIGHT_MIN_STORAGE_GB` work the same way. NVIDIA does not support Run:ai below its documented minimum hardware.

## Upgrades and rollback

Rollback is disabled for this blueprint: the Run:ai control plane migrates its database on upgrade, and older versions cannot run on a migrated database. Upgrade forward only, to a newer blueprint version.

## Remove Run:ai

1. In **SUSE AI Factory › Workloads**, delete the NVIDIA RunAI workload. This uninstalls the Helm releases.
2. Uninstall keeps data: the databases, the CA, the cluster record, the `runai` and `runai-backend` namespaces and the `clusters.run.ai` CRD stay, so a reinstall resumes where it left off. For a clean start, remove them:

   ```bash
   kubectl delete namespace runai-lab runai runai-backend --ignore-not-found
   kubectl delete crd clusters.run.ai
   ```

   This permanently deletes the volumes, data and Secrets in those namespaces, and any remaining Run:ai Cluster objects.

LaunchPad tears down the environment at reservation expiry.

## References

- [NVIDIA Run:ai documentation](https://run-ai-docs.nvidia.com/)
- [SUSE AI Factory documentation](https://documentation.suse.com/suse-ai-factory/latest/index.html)
- [SUSE `aif` repository](https://github.com/SUSE/aif): the blueprint is `charts/aif-operator/files/blueprints/nvidia-runai-1.0.0.yaml` in the [2.5.0 release](https://github.com/SUSE/aif/releases/tag/aif-operator-2.5.0)
