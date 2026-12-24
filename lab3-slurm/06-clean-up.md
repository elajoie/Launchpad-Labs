# 6. Clean up

## Keep your results (optional)

Deleting the workload deletes `slurm-shared`, with the Python environment, the model cache and your adapters. To keep the adapters, copy them out first. In the System Console:

```bash
LOGIN=$(kubectl -n slurm get pods -o name | grep slurm-login | head -1)
kubectl -n slurm exec slurm-worker-l40s-0 -c slurmd -- python3 -c 'import sys, tarfile; t = tarfile.open(fileobj=sys.stdout.buffer, mode="w|gz"); [t.add("/shared/" + p, arcname=p) for p in ("runs", "jobs/logs")]; t.close()' > lab3-results.tgz
ls -lh lab3-results.tgz
```

## Delete the workload

Cancel anything still queued, in the login pod: `scancel --user=root`. Then open **SUSE AI Factory › Workloads**, select the Slurm workload and delete it. Fleet removes the Slurm cluster, then the operator and its CRDs.

```bash
kubectl -n slurm get pods,pvc
kubectl -n slinky get pods
kubectl get crd | grep slinky.slurm.net
```

Remove what the workload does not own: the controller's state claim, created by the operator, and the `slurm` namespace you created:

```bash
kubectl -n slurm delete pvc --all
kubectl delete namespace slurm
kubectl delete namespace slinky --ignore-not-found
```

Optionally remove the blueprints too:

```bash
kubectl delete blueprints.ai-factory.suse.com slurm-gpu-1-0-0 slurm-gpu-1-1-0 --ignore-not-found
```

**Checkpoint:** no pods, claims or CRDs from this lab remain, and every GPU is free:

```bash
kubectl describe node | grep -A8 'Allocated resources' | grep nvidia.com/gpu
```

## Diagnose the failing layer

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Install waits at `slurm-operator`; the AIWorkload reports a chart error | Application Collection credentials missing, or the account lacks the SUSE AI subscription | Check the operator's credentials (chapter 1) and `helm show chart oci://dp.apps.rancher.io/charts/slurm-operator --version 1.3.0` |
| Slurm pods show `ImagePullBackOff` | They started before AI Factory added its pull secret to the namespace's ServiceAccounts, or the account lacks Prime for the Slurm images | `kubectl -n slurm get sa default -o jsonpath='{.imagePullSecrets}'`; then delete the failing pods, and the operator recreates them with the secret |
| `slurm` chart fails: `no matches for kind "Controller"` or a webhook connection error | The cluster chart started before the operator's CRDs or webhook were ready | Check `kubectl -n slinky get pods` and `kubectl get crd \| grep slinky`; the bundle retries on its own |
| Pods rejected: `violates PodSecurity "baseline:latest": privileged` | Namespace `slurm` not labeled before the install | `kubectl label namespace slurm pod-security.kubernetes.io/enforce=privileged`; the operator keeps retrying and the pods start |
| `slurm-worker-l40s-1` stays `Pending` with `didn't match pod anti-affinity rules` | `oversubscribeNode` is off, so each Slurm node needs its own Kubernetes node | Run `configure.sh` with `kubectl` working, so it sets `oversubscribeNode` to match the GPU servers, then publish and install the blueprint again |
| `slurm-worker-l40s-*` `Pending` with `didn't match Pod's node affinity/selector` | No node has the label `nvidia.com/gpu.present=true`, which GPU Feature Discovery in the GPU Operator sets | Check `kubectl get nodes -L nvidia.com/gpu.present`; enable GPU Feature Discovery, or label the GPU nodes |
| A `slurmd` pod lists more GPUs with `nvidia-smi -L` than its limit (chapter 2) | The pod is privileged and sees every GPU of its server, so Slurm's GPU binding would hand out GPUs of the other pod | Use `./configure.sh per-node` (one pod per server) or `--no-bind`, then publish and install the blueprint again |
| Slurm node `l40s-*` stays `down` or `inval`; slurmd log shows `gpu/nvidia`, `gres` or `cgroup` errors | GPU binding could not start: no GPU device files found, or the cgroup controllers aren't available in the pod | Record the log; reinstall with `./configure.sh … --no-bind` |
| `CUDA_VISIBLE_DEVICES` empty in jobs, and jobs on one node share GPU 0 | GPU binding is off (`--no-bind`) | Expected with counting only; turn binding on, or give each job a whole node |
| `slurm-worker-l40s-*` `Pending` with `Insufficient nvidia.com/gpu` | Another workload, such as Lab 1 or Lab 2, holds the GPUs, or the size set with `configure.sh` needs more GPUs than are free | Delete the other workload; chapter 1 shows what holds GPUs. Or size the cluster smaller (chapter 2) and apply a new blueprint version |
| Login pod `Pending` or its Service stuck `<pending>` | The chart's default `LoadBalancer` Service | The blueprint sets `ClusterIP`; use `kubectl exec` |
| Claim `slurm-shared` `Pending` | `nfs-client` missing or not `ReadWriteMany` | `kubectl get storageclass nfs-client`; `kubectl -n slurm describe pvc slurm-shared` |
| `sinfo` shows nodes `down` or `unk` | `slurmd` pods not Running, or not registered yet | `kubectl -n slurm logs slurm-worker-l40s-0 -c slurmd --tail=50` |
| Jobs stay `PD` with reason `ReqNodeNotAvail` or `Resources` | Nodes drained or busy | `sinfo -R` shows why; `scontrol update nodename=<node> state=resume` |
| `srun --gres=gpu:1` fails with `Invalid generic resource (gres) specification` | `GresTypes` or the NodeSet's `Gres` missing | Check `scontrol show config \| grep GresTypes` and `scontrol show node l40s-0 \| grep Gres` |
| Setup job fails while downloading uv, Python or packages | No egress from the pods to `github.com`, `pypi.org`, `download.pytorch.org` or `huggingface.co`. The `slurmd` image has no `curl` or `tar`; the job uses its `python3` instead | Check egress to each host with the check in [First jobs](03-first-jobs.md). A `403` from `https://download.pytorch.org/` itself is normal: only its `/whl/` paths are public |
| `execve(): hostname: No such file or directory`, or `curl: command not found` in the login pod | The images are minimal: `slurmd` has no `hostname`, `ip`, `curl` or `tar`; the login image has no `curl` or `awk` | Use bash built-ins, such as `$HOSTNAME`, and the images' `python3` |
| Setup job fails downloading PyTorch | No egress to `download.pytorch.org` or `pypi.org`, or the shared volume is full | Check egress and `df -h /shared`; rerun, uv resumes from its cache |
| `torch.cuda.is_available()` is `False` on an `l40s` node | The job ran without `--gres=gpu:N`, or the driver is older than 570 for CUDA 12.8 | Ask for the GPU; check `nvidia-smi` on the host |
| Multi-GPU job hangs at the start, or `NCCL WARN … Connection refused` | The rendezvous port or the pod network between the pods is blocked, for example by a NetworkPolicy | Check `kubectl -n slurm get networkpolicy`; rerun with `NCCL_DEBUG=INFO` in `train-ddp.sbatch` |
| `RESULT` appears twice in one log | The processes didn't form one job | Use the `train_lora_ddp.py` from this repository, which starts the process group itself |
| REST calls return `401` or `Authentication failure` | Missing or expired token | Run `TOKEN=$(scontrol token lifespan=900)` again (chapter 5) |
| `srun: fatal: auth/jwt is not supported for use with srun` | `SLURM_JWT` is exported in the shell, so the Slurm commands try to use the REST token | `unset SLURM_JWT`, or open a new login shell |
| REST calls return `404` | Wrong API version | `python3 /shared/jobs/slurm_rest.py versions` lists the versions; set `SLURM_REST_VERSION` to one of them |
| Namespace `slurm` stuck `Terminating` | Slurm resources kept their finalizers after the operator was removed | `kubectl -n slurm get controllers,nodesets,loginsets,restapis -o name \| xargs -r kubectl -n slurm patch --type merge -p '{"metadata":{"finalizers":null}}'` |
| A job stays `PD` with reason `PartitionNodeLimit` | It asks for more nodes than partition `l40s` has, usually because `/shared/jobs/cluster.env` is from another `configure.sh` run than the installed blueprint | Cancel it; run `./configure.sh` with the installed size and copy the job files again (chapter 3) |

## References

- [NVIDIA Slinky](https://www.nvidia.com/en-us/software/slinky/) and [NVIDIA Slurm and Slinky support](https://www.nvidia.com/en-us/software/slurm-slinky-support/)
- [Slinky slurm-operator documentation](https://slinky.schedmd.com/) and its [installation guide](https://slinky.schedmd.com/slurm-operator/v1.0.3/installation.html)
- [SUSE Application Collection: Slurm Operator](https://apps.rancher.io/applications/slurm-operator) and [Slurm Cluster](https://apps.rancher.io/applications/slurm)
- [Slurm documentation](https://slurm.schedmd.com/documentation.html): `sbatch`, `srun`, GRES, the REST API
- [NVIDIA: Running large-scale GPU workloads on Kubernetes with Slurm](https://developer.nvidia.com/blog/running-large-scale-gpu-workloads-on-kubernetes-with-slurm/)
