# Lab 3 QA runbook: Slurm on Kubernetes

Raw steps for QA. Run in order in the LaunchPad System Console. `UI:` lines are clicks in Rancher. `Expect:` lines are the pass condition. Slurm commands run in the login pod through the helper `S`, which loads the cluster size first.

## 0. Preconditions

```bash
export LAB_BRANCH=main             # set a branch name to test unmerged changes
export WORKERS=2 GPUS_PER_WORKER=1 # cluster size: 1 1 for a single-GPU run, 1 2 for one node with two GPUs
export BIND=                       # empty: GPU binding on (default); --no-bind to test counting only
```

- Multi-server cluster (GPU VMs or bare-metal RKE2): use `./configure.sh per-node $BIND` in step 2 instead, then `source ~/lab3/jobs/cluster.env` to set WORKERS and GPUS_PER_WORKER.

- Single-GPU run (`1 1`): skip the second training run in step 9, step 10 and the `l40s-1` checks; expectations below are written for `2 1`, with the general rule in brackets.

- Application Collection credentials set in the AI Factory operator (Lab 1 QA steps 1–2), with SUSE AI and Prime access.
- Lab 1 and Lab 2 workloads removed, or a fresh reservation.

## 1. Platform checks

```bash
nvidia-smi -L
kubectl get nodes -o custom-columns=NODE:.metadata.name,CPU:.status.allocatable.cpu,MEM:.status.allocatable.memory,GPU:.status.allocatable.nvidia\\.com/gpu
kubectl get pods -A -o json | jq -r '.items[] | select(.status.phase=="Running") | select(.spec.containers[].resources.limits["nvidia.com/gpu"]) | "\(.metadata.namespace)/\(.metadata.name)"' | sort -u
kubectl -n cert-manager get pods
kubectl get storageclass nfs-client
kubectl -n aif-operator get deployments -L helm.sh/chart
helm registry login dp.apps.rancher.io -u '<application-collection-user>'
helm show chart oci://dp.apps.rancher.io/charts/slurm-operator --version 1.3.0 | grep -E '^(name|version|appVersion)'
helm show chart oci://dp.apps.rancher.io/charts/slurm --version 1.3.0 | grep -E '^(name|version|appVersion)'
```

- Expect: 2 × L40S; GPU allocatable 2 [≥ WORKERS × GPUS_PER_WORKER free]; no pods holding GPUs; cert-manager Running; `nfs-client` exists; operator chart 2.5.0; both charts 1.3.0, Slurm appVersion 26.05.6.

## 2. Namespace and files

```bash
kubectl create namespace slurm
kubectl label namespace slurm pod-security.kubernetes.io/enforce=privileged
rm -rf ~/launchpad-labs ~/lab3
git clone -b "$LAB_BRANCH" https://github.com/elajoie/Launchpad-Labs.git ~/launchpad-labs
git -C ~/launchpad-labs rev-parse --short HEAD
cp -r ~/launchpad-labs/lab3-slurm ~/lab3 && ls ~/lab3/blueprints ~/lab3/jobs
cd ~/lab3 && ./configure.sh $WORKERS $GPUS_PER_WORKER $BIND && cd ~
source ~/lab3/jobs/cluster.env && echo $WORKERS $GPUS_PER_WORKER $TOTAL_GPUS
grep -n 'lab-size' ~/lab3/blueprints/*.yaml
~/lab3/configure.sh 0 1; echo "exit $?"
```

- Expect: namespace labeled; two blueprints; `cluster.env env.sh hello.sbatch setup-env.sbatch train-ddp.sbatch train_lora_ddp.py`; configure prints the size; the `lab-size` lines show `replicas: $WORKERS`, `nvidia.com/gpu: $GPUS_PER_WORKER`, `gpu:$GPUS_PER_WORKER`, CPUs 6×G, memory 24×G GiB in both files; `oversubscribeNode: true` on LaunchPad [false when every worker gets its own GPU server]; `lab-bind` lines active (commented with `#~` for `--no-bind`); `cluster.env` has `GPU_BINDING=on` [off]; `0 1` is refused with exit 1 and changes nothing.

## 3. Install 1.0.0

```bash
kubectl apply -f ~/lab3/blueprints/slurm-gpu-1.0.0.yaml
kubectl get blueprints.ai-factory.suse.com | grep slurm
```

- UI: **SUSE AI Factory › Blueprints › Slurm on Kubernetes (GPU)** › **Install** › namespace `slurm` › **Install**.

```bash
kubectl -n slinky get pods
kubectl get crd | grep slinky.slurm.net
kubectl -n slurm get controllers,nodesets,loginsets,restapis
kubectl -n slurm get pods -w
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd \
  -o custom-columns=POD:.metadata.name,GPU:.spec.containers[*].resources.limits.nvidia\\.com/gpu,NODE:.spec.nodeName
kubectl -n slurm get pvc
kubectl -n slurm get configmap -o name | grep -i config
kubectl -n slurm get configmap slurm-config-extra -o jsonpath='{.data.gres\.conf}{.data.cgroup\.conf}'
for p in $(kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd -o name | grep l40s); do
  echo "== $p"; kubectl -n slurm exec $p -c slurmd -- sh -c 'nvidia-smi -L; ls /dev/nvidia[0-9]*'
done
kubectl -n slurm logs slurm-worker-l40s-0 -c slurmd | grep -i -E 'gres|gpu|cgroup' | head -20
```

- Expect (binding): `gres.conf` `AutoDetect=nvidia` and `cgroup.conf` with `ConstrainDevices=yes` (from ConfigMap `slurm-config-extra`; record the name if it differs); each slurmd pod lists exactly its limit of GPUs, no UUID in two pods; slurmd log shows the GPU found by AutoDetect and no cgroup errors. If a pod lists more GPUs than its limit, record it: binding is unsafe for that layout (use `per-node` or `--no-bind`). If slurmd fails on cgroups or `gpu/nvidia`, record the log lines and retest with `--no-bind`.
- Expect: operator and webhook Running; 6 CRDs; `slurm-controller-0`, `slurm-login-lab-…`, `slurm-restapi-…`, `slurm-worker-l40s-0`, `slurm-worker-l40s-1` [WORKERS pods] Running; each worker GPU 1 [GPUS_PER_WORKER]; `slurm-shared` Bound (RWX, nfs-client); workload **Active**.

## 4. Login and nodes

```bash
LOGIN=$(kubectl -n slurm get pods -o name | grep slurm-login | head -1); echo $LOGIN
S() { kubectl -n slurm exec $LOGIN -- bash -lc "source /shared/jobs/cluster.env 2>/dev/null; $*"; }
S sinfo
S "sinfo -N -l"
S "scontrol show node l40s-0 | grep -E 'NodeName|CPUTot|RealMemory|Gres|State'"
```

- Expect: partition `l40s*` with 2 [WORKERS] idle nodes `l40s-[0-1]`; CPUTot 6 [6×G], RealMemory ≈ 24576 [24576×G], `Gres=gpu:1` [gpu:G].

## 5. Interactive jobs

```bash
S 'srun bash -c "echo \$HOSTNAME"'
S 'srun --nodes=$WORKERS bash -c "echo \$HOSTNAME"'
S srun --gres=gpu:1 nvidia-smi -L
S srun --nodes=$WORKERS --gres=gpu:$GPUS_PER_WORKER nvidia-smi -L
S 'srun --gres=gpu:1 bash -c "echo \$HOSTNAME CUDA_VISIBLE_DEVICES=\$CUDA_VISIBLE_DEVICES; nvidia-smi -L"'
S "scontrol show node -d l40s-0 | grep -i gres"
```

- Expect: hostnames `l40s-0` / `l40s-1` [l40s-0 … l40s-(W−1)]; one L40S per node [G per node]; two different GPU UUIDs in the fourth command [TOTAL_GPUS, each once]; binding: the one-GPU job sees exactly one GPU and `CUDA_VISIBLE_DEVICES` is set, node Gres lists the detected GPU type and index [--no-bind: the job sees all of its node's GPUs, variable empty].

## 6. Copy job files

```bash
kubectl -n slurm exec $LOGIN -- mkdir -p /shared/jobs/data /shared/jobs/logs /shared/runs
for f in ~/lab3/jobs/*; do kubectl -n slurm exec -i $LOGIN -- sh -c "cat > /shared/jobs/$(basename $f)" < "$f"; done
for f in ~/launchpad-labs/lab2-runai/notebooks/data/*.jsonl; do kubectl -n slurm exec -i $LOGIN -- sh -c "cat > /shared/jobs/data/$(basename $f)" < "$f"; done
S "ls -l /shared/jobs /shared/jobs/data"
```

- Expect: 6 job files including `cluster.env`; `triage-train.jsonl` and `triage-eval.jsonl`; `S 'echo $WORKERS $GPUS_PER_WORKER $TOTAL_GPUS'` prints the size.

## 7. Batch job and queueing

```bash
S 'cd /shared/jobs && sbatch --nodes=$WORKERS --gres=gpu:$GPUS_PER_WORKER hello.sbatch'
sleep 20; S "cat /shared/jobs/logs/hello-*.out"
S 'for i in $(seq 1 $((TOTAL_GPUS + 1))); do sbatch --job-name=sleep$i --gres=gpu:1 --output=/shared/jobs/logs/%x-%j.out --wrap "sleep 120"; done; squeue'
S 'squeue --start; scancel --name=sleep$((TOTAL_GPUS + 1)); squeue'
S "sbatch --array=0-5 --gres=gpu:1 --output=/shared/jobs/logs/array-%A_%a.out --wrap 'echo task \$SLURM_ARRAY_TASK_ID on \$HOSTNAME; sleep 20'"
kubectl -n slurm get pods
kubectl -n slurm exec slurm-worker-l40s-0 -c slurmd -- ps -eo pid,user,args | grep -E 'slurmstepd|sleep'
sleep 150; S "cat /shared/jobs/logs/array-*.out; squeue"
```

- Expect: hello output with 2 [WORKERS] tasks on `l40s-0` and `l40s-1`, one GPU each [G each]; `sleep3` [sleep(T+1)] `PD (Resources)` while 2 [TOTAL_GPUS] run; no new pods for jobs; 6 array lines across both nodes [all workers]; empty queue at the end. `1 2` or `per-node` with binding: check `S 'srun -N1 --gres=gpu:1 nvidia-smi -L & srun -N1 --gres=gpu:1 nvidia-smi -L; wait'` lists two different UUIDs.

## 8. Shared environment

```bash
S "cd /shared/jobs && sbatch setup-env.sbatch"
S squeue
S "tail -n 20 /shared/jobs/logs/setup-env-*.out"     # repeat until done (5-15 min)
S "du -sh /shared/venv /shared/hf-cache"
```

- Expect: log ends with `torch 2.9.1+cu128 CUDA 12.8 | transformers 5.27.1 | peft 0.22.0`, `GPU: NVIDIA L40S`, `model cached at …`, `== environment ready`.

## 9. Training: one GPU, then every GPU

```bash
S 'cd /shared/jobs && NPROC=1 sbatch --nodes=1 --gres=gpu:1 train-ddp.sbatch'
S squeue                                          # wait until finished
S 'cd /shared/jobs && sbatch --nodes=$WORKERS --gres=gpu:$GPUS_PER_WORKER train-ddp.sbatch'   # skip for 1 1
S squeue                                          # NODELIST l40s-[0-1]
nvidia-smi --query-gpu=index,utilization.gpu,memory.used --format=csv
S "grep -h -E '^\[rank|RESULT|Error|error' /shared/jobs/logs/lora-ddp-*.out"
S "ls /shared/runs/*/adapter"
```

- Expect: 1-GPU run: `[rank 0/1]`, one `RESULT` with `nodes 1`, `gpus 1`, `steps 120`; every-GPU run: `[rank 0/2]` on one node and `[rank 1/2]` on the other [ranks 0…T−1, G per node], exactly one `RESULT` with `nodes 2` [W], `gpus 2` [T], `steps 60` [120/T, rounded up], shorter `train_seconds`; every GPU busy during it; `all three` scores close to each other and to Lab 2; adapters present. Record both `train_seconds` and scores.

## 10. Drain and resume

```bash
S 'scontrol update nodename=l40s-$((WORKERS - 1)) state=drain reason="lab maintenance"; sinfo'
S 'for i in $(seq 1 $((TOTAL_GPUS - GPUS_PER_WORKER + 1))); do sbatch --job-name=drain$i --gres=gpu:1 --output=/shared/jobs/logs/%x-%j.out --wrap "sleep 60"; done; squeue'
S 'scontrol update nodename=l40s-$((WORKERS - 1)) state=resume; sleep 5; squeue; sinfo'
```

- Expect: `l40s-1` [last worker] `drain`; one job `PD`; after resume it runs on that node; all nodes back in service. With one worker every drain job waits until the resume.

## 11. Scale the NodeSet

```bash
kubectl -n slurm get nodesets
kubectl -n slurm scale nodeset slurm-worker-l40s --replicas=$((WORKERS - 1))
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd -w
kubectl describe node | grep -A8 'Allocated resources' | grep nvidia.com/gpu
S sinfo
kubectl -n slurm scale nodeset slurm-worker-l40s --replicas=$WORKERS
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd -w
S sinfo
```

- Expect: `slurm-worker-l40s-1` [the last worker pod] terminates; GPUs allocated drop to 1 [T−G]; that node down in `sinfo`; after scaling up all pods Running and all nodes `idle` (if `l40s-1` stays drained: `S "scontrol update nodename=l40s-1 state=resume"`; record it).

## 12. REST API

```bash
kubectl -n slurm exec -i $LOGIN -- bash -s <<'EOF'
source /shared/jobs/cluster.env
export $(scontrol token lifespan=900)
API=http://slurm-restapi.slurm:6820/slurm/v0.0.45
curl -s -H "X-SLURM-USER-TOKEN: $SLURM_JWT" http://slurm-restapi.slurm:6820/openapi/v3 | grep -o '/slurm/v0\.0\.[0-9]*/ping' | sort -u
curl -s -H "X-SLURM-USER-TOKEN: $SLURM_JWT" $API/ping/ | grep -E '"hostname"|"pinged"|"mode"'
curl -s -H "X-SLURM-USER-TOKEN: $SLURM_JWT" $API/nodes/ | grep -E '"name"|"state"' | paste - - | head
curl -s -H "X-SLURM-USER-TOKEN: $SLURM_JWT" -H "Content-Type: application/json" -X POST $API/job/submit -d '{
  "job": {"name": "rest-hello", "partition": "l40s", "current_working_directory": "/shared/jobs",
          "standard_output": "/shared/jobs/logs/rest-hello-%j.out",
          "environment": ["PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"],
          "nodes": "'$WORKERS'", "tasks": '$WORKERS'},
  "script": "#!/bin/bash\nsrun bash -c \"echo \\$HOSTNAME\"\n"}' | grep -E '"job_id"|"error"'
sleep 15; cat /shared/jobs/logs/rest-hello-*.out
EOF
```

- Expect: `v0.0.45` listed; ping shows the controller `UP`/pinged; two nodes [W]; a `job_id`; output `l40s-0` and `l40s-1` [one line per worker]. If `v0.0.45` is missing, record the listed versions.

## 13. Upgrade to 1.1.0

```bash
diff ~/lab3/blueprints/slurm-gpu-1.0.0.yaml ~/lab3/blueprints/slurm-gpu-1.1.0.yaml
kubectl apply -f ~/lab3/blueprints/slurm-gpu-1.1.0.yaml
kubectl get blueprints.ai-factory.suse.com | grep slurm
kubectl get aiworkloads.ai-factory.suse.com -A \
  -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,BLUEPRINT:.spec.source.blueprint.name,VERSION:.spec.source.blueprint.version
export WL_NS=<namespace> WL=<name>      # the slurm-gpu row
```

- UI: **SUSE AI Factory › Workloads** › Slurm workload › upgrade to **1.1.0**. Or:

```bash
kubectl -n $WL_NS patch aiworkloads.ai-factory.suse.com $WL --type merge \
  -p '{"spec":{"source":{"blueprint":{"version":"1.1.0"}}}}'
kubectl -n slurm get nodesets
kubectl -n slurm get pods -l app.kubernetes.io/name=slurmd -w
S sinfo
S 'srun --partition=cpu --nodes=2 bash -c "echo \$HOSTNAME"'
S "srun --partition=cpu /shared/venv/bin/python -c 'import torch; print(\"CUDA available:\", torch.cuda.is_available())'"
S "srun --gres=gpu:1 nvidia-smi -L"
```

- Check first: `grep -n 'lab-size' ~/lab3/blueprints/slurm-gpu-1.1.0.yaml` shows the same size as 1.0.0.
- Expect: blueprints `1-0-0` and `1-1-0`; NodeSets `slurm-worker-l40s` and `slurm-worker-cpu`; pods `slurm-worker-cpu-0/1` Running; `l40s-*` pods not restarted; partitions `l40s*` and `cpu`; hostnames `cpu-0`, `cpu-1`; `CUDA available: False`; GPU job still works.

## 14. Clean up

```bash
kubectl -n slurm exec slurm-worker-l40s-0 -c slurmd -- python3 -c 'import sys, tarfile; t = tarfile.open(fileobj=sys.stdout.buffer, mode="w|gz"); [t.add("/shared/" + p, arcname=p) for p in ("runs", "jobs/logs")]; t.close()' > lab3-results.tgz; ls -lh lab3-results.tgz
S "scancel --user=root"
```

- UI: **SUSE AI Factory › Workloads** › delete the Slurm workload.

```bash
kubectl -n slurm get pods,pvc
kubectl -n slinky get pods
kubectl get crd | grep slinky.slurm.net
kubectl -n slurm delete pvc --all
kubectl delete namespace slurm
kubectl delete namespace slinky --ignore-not-found
kubectl delete blueprints.ai-factory.suse.com slurm-gpu-1-0-0 slurm-gpu-1-1-0 --ignore-not-found
kubectl describe node | grep -A8 'Allocated resources' | grep nvidia.com/gpu
```

- Expect: archive written; no Slurm pods, PVs or CRDs remain; namespaces gone; GPUs allocated 0. If `slurm` sticks in `Terminating`, apply the finalizer fix from chapter 6 and record it.
