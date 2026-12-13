# 5. Operate and clean up

## Diagnose the failing layer

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Overlay bundle errors with `no matches for kind "DynamoGraphDeployment"` | The Dynamo operator is not Ready yet, or `dependsOn` is missing | Check `kubectl -n dynamo-system get pods`. Fleet retries the overlay once the CRD exists |
| Platform component cannot fetch its chart | NGC credentials missing, or a different ClusterRepo name | Check *SUSE AI Factory › Settings* and `kubectl get clusterrepos \| grep dynamo`. Use the name shown in `chartRepo` |
| Worker pods `Pending` | A GPU is held by another workload, or the PVC is unbound | `kubectl describe pod`. Both GPUs must be free; check the `nfs-client` StorageClass |
| Worker log fills with `ibv_reg_mr … Please set max locked memory (ulimit -l)` | UCX is trying InfiniBand/RDMA for the KV transfer | Keep `UCX_TLS=^ib` on the workers, as in the lab blueprints |
| Workers `CrashLoopBackOff` with CUDA out-of-memory | Context too long for the remaining KV-cache memory | Lower `--max-model-len` to `16384` in a new blueprint version |
| Model download fails | Bad `HF_TOKEN`, or no egress to huggingface.co | Fix the secret and delete the pod |
| Requests hang after prefill | NIXL KV transfer failing over PCIe | Check that both worker logs show NIXL initialised, and that the runtime image tag matches the platform version (1.7.0) |
| LiteLLM returns `Connection refused` or 5xx for `qwen3-8b` | Dynamo workers still loading, or the frontend Service has a different name | Wait for the workers; then `kubectl -n token-factory get svc` and fix `api_base` in the LiteLLM UI or a new blueprint version |
| `litellm-postgresql-0` or `litellm` in `ImagePullBackOff`: `dp.apps.rancher.io/… no basic auth credentials` | A blueprint lists its own `imagePullSecrets`, so the operator does not add `suse-ai-pull-combined` | Keep `global.imagePullSecrets: []` in the LiteLLM values, and check the Application Collection credentials in **SUSE AI Factory › Settings** |
| `litellm` or `litellm-migrations` in `ImagePullBackOff`: `registry.suse.com/ai/containers/litellm-database … insufficient_scope: authorization failed` | The SUSE Registry credential is not a registration code entitled to SUSE AI, or the pod lacks `suse-ai-pull-combined` | Check the pod's `imagePullSecrets`; set user `regcode` and a SUSE AI registration code as the SUSE Registry credential in **SUSE AI Factory › Settings**, then delete the pods |
| Upgrade to 1.1.0 fails: `admission webhook "vdynamographdeployment.kb.io" denied the request … component topology is immutable` | The 1.1.0 blueprint edits the 1.0.0 graph in place instead of replacing it | Use the 1.1.0 blueprint from this repository, which names its graph `token-factory-agg` |
| LiteLLM pod fails at start | `litellm-credentials` missing, or Postgres PVC `Pending` | Recreate the Secret (see [Deploy the factory](02-deploy.md)); check the StorageClass |

## Remove your lab resources

LaunchPad resets the server at the end of your reservation. To clean up earlier:

1. **SUSE AI Factory › Workloads**: delete the token factory workload. This uninstalls its three components, the Dynamo operator included, and deletes both volumes: `model-cache` and the LiteLLM Postgres volume.
2. Check that no volumes remain, then remove what the blueprint did not create:

   ```bash
   kubectl -n token-factory get pvc               # expect: No resources found
   kubectl -n token-factory get dynamographdeployment,pods
   kubectl delete namespace token-factory         # your Secrets and the Ingress
   kubectl delete namespace dynamo-system --ignore-not-found
   kubectl delete blueprint dynamo-token-factory-2gpu-1-0-0 dynamo-token-factory-2gpu-1-1-0 --ignore-not-found
   ```

If `model-cache` stays in `Terminating`, a worker pod still holds it: the Dynamo operator was removed before it could delete the serving graph's pods. Delete the leftover pods with `kubectl -n token-factory delete pods --all`, and the volume goes.

Deleting a PVC deletes its PersistentVolume when the StorageClass `reclaimPolicy` is `Delete`. Check with `kubectl get storageclass nfs-client -o jsonpath='{.reclaimPolicy}'`; with `Retain`, remove the released PersistentVolumes by hand.

## Next labs in the series

- **Lab 2: Feed a RAG blueprint from the factory.** Deploy *NVIDIA RAG (minimal)* and point its LLM endpoint at `http://litellm.token-factory:4000/v1` with its own virtual key.
- **Lab 3: Publish from a Git blueprint catalog.** Move these blueprints into a `BlueprintCatalog` repository synced by Fleet.
- **Lab 4: Observe and secure.** Add SUSE Observability for DCGM and Dynamo metrics, and SUSE Security network policies around the Dynamo frontend.

## References

- [SUSE AI Factory documentation](https://documentation.suse.com/suse-ai-factory/latest/index.html)
- [SUSE AI Factory – Managing blueprints](https://documentation.suse.com/suse-ai-factory/latest/html/AI-Factory-NVIDIA-usage/ai-factory-managing-blueprints.html)
- [SUSE `aif` repository](https://github.com/SUSE/aif) and its [2.5.0 release](https://github.com/SUSE/aif/releases/tag/aif-operator-2.5.0)
- [NVIDIA Dynamo documentation](https://docs.nvidia.com/dynamo/latest/)
- [Dynamo GitHub – vLLM deploy examples](https://github.com/ai-dynamo/dynamo/tree/main/examples/backends/vllm/deploy)
- [NVIDIA Dynamo Enterprise collection (NGC)](https://catalog.ngc.nvidia.com/orgs/nvidia/ai-dynamo/collections/dynamo-enterprise)
