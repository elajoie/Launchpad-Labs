# 4. Operate and clean up

## Diagnose the failing layer

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Install waits at `aif-overlay` | A preflight check fails | Read `kubectl -n runai-backend get cm runai-preflight-result -o jsonpath='{.data.findings}'` and the preflight pod's events |
| Preflight: too few CPU cores, memory or disk | The server is below NVIDIA's minimum (20 cores, 32 GB, 160 GB) | Use a larger server. For a lab only, an administrator can lower a threshold (below) |
| Preflight: no default StorageClass, no IngressClass, or missing cert-manager or Prometheus Operator CRDs | A prerequisite was unticked but is not on the cluster | Reinstall with that prerequisite ticked, or install it first |
| Two copies of cert-manager, Prometheus Operator or the GPU Operator conflict | A prerequisite the cluster already had was left ticked | Untick it; remove the duplicate release |
| Chart download or image pull fails with `403` from NGC | The NGC key is not entitled to Run:ai | Use a key with the Run:ai entitlement in **SUSE AI Factory › Settings** |
| Registration waits: `Ingress … has no address in its status` | The ingress controller has not published an address for `runai-backend-ingress` | `kubectl -n runai-backend get ingress`; check the default IngressClass and its controller |
| Browser cannot open the Run:ai address | No route from the browser to the node IP, or no public DNS for sslip.io | Use a browser that reaches the node IP; check `dig runai.<node-ip>.sslip.io` |
| `runai-install-info` shows a `lastError` naming a permission set | The registrar's Run:ai grant was refused | Read `lastError` and `grantedRoles`; see the blueprint description on registrar credentials |
| `wildcardCertificate` not ready | The self-signed issuer cannot issue the `*.<domain>` certificate for workload URLs | Registration does not wait for it; only workload URLs need it |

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
