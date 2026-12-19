# 6. Create and run an interactive workload

Run:ai has three kinds of workload: **workspaces** for interactive work, **training** for batch jobs, and **inference** for serving. A workspace is a container with a tool you connect to, such as JupyterLab, VS Code or a terminal, that holds its GPU until you stop it.

You build one from the assets you prepared, plus two more:

| Asset | What it defines | This lab |
| --- | --- | --- |
| Environment | Image, tool, command, environment variables | `pytorch-jupyter`: NGC PyTorch with JupyterLab, `HF_TOKEN` from the credential |
| Compute resource | GPUs, CPU and memory per pod | `l40s-1`: one GPU |
| Data sources | Code and storage | `launchpad-labs` and `lora-work` from chapter 5 |
| Credential | Secrets | `hf-token` from chapter 4, used by the environment |

## Create the environment

The built-in `jupyter-lab` environment uses a CPU-only image. For GPU fine-tuning, use the NGC PyTorch container: PyTorch, CUDA and JupyterLab, tested by NVIDIA.

1. Open **Workload manager › Environments** and click **+NEW ENVIRONMENT**.
2. **Cluster:** your cluster. **Scope:** project `lab`. **Name:** `pytorch-jupyter`.
3. **Image:** **Custom image**, Image URL `nvcr.io/nvidia/pytorch:26.11-py3`. **Image pull policy:** pull if not present.
4. **Workload architecture:** **Standard**. **Workload type:** **Workspace**.
5. **Tool:** **Jupyter**, connection type **External URL**, **Auto generate**, container port `8888`.
6. **Command:** `jupyter`
7. **Arguments:**

   ```text
   lab --ip=0.0.0.0 --port=8888 --no-browser --allow-root --ServerApp.base_url=/${RUNAI_PROJECT}/${RUNAI_JOB_NAME} --ServerApp.token='' --ServerApp.allow_origin='*' --ServerApp.root_dir=/workspace
   ```

   Run:ai sets `RUNAI_PROJECT` and `RUNAI_JOB_NAME` in the container. With path-based routing, the default on this install, Jupyter must serve under `/<project>/<workload>`, the path Run:ai routes to it.
8. **Environment variables:** click **+ENVIRONMENT VARIABLE** twice:
    - Name `HF_TOKEN`, source **Credentials**, credential `hf-token`, secret key `HF_TOKEN`.
    - Name `HF_HOME`, source **Custom**, value `/workspace/work/hf-cache`. This keeps the model download on the work volume.
9. **UID/GID:** **From the image**. The NGC image runs as root.
10. Click **CREATE ENVIRONMENT**.

**Security note.** `--ServerApp.token=''` turns off Jupyter's own login, as in Run:ai's Jupyter quickstart, so anyone who can reach the URL can run code in the container. That is acceptable on a single-user LaunchPad server. For shared clusters, keep a Jupyter token or restrict the tool's access in Run:ai.

## Create the compute resource

1. Open **Workload manager › Compute resources** and click **+NEW COMPUTE RESOURCE**.
2. **Scope:** project `lab`. **Name:** `l40s-1`.
3. **GPU devices per pod:** `1`, whole GPU.
4. **CPU compute request:** `4` cores. **CPU memory request:** `16` GB.
5. Click **CREATE COMPUTE RESOURCE**.

The built-in `one-gpu` resource also works. It requests only a token amount of CPU and memory.

## Create the workspace

1. Open **Workload manager › Workloads**, click **+NEW WORKLOAD**, then **Workspace**.
2. **Cluster:** your cluster. **Project:** `lab`. Select **Start from scratch**.
3. **Name:** `lora-lab`. Click **CONTINUE**.
4. **Environment:** select `pytorch-jupyter`.
5. **Compute resource:** select `l40s-1`.
6. **Data sources:** select `launchpad-labs` and `lora-work`.
7. Click **CREATE WORKSPACE**.

The Run:ai scheduler places the pod on a GPU from the project's quota. The first start pulls the NGC image, about 10 GB, so allow 5–15 minutes:

```bash
kubectl -n runai-lab get pods -w
```

When the pod is Running, find it and look at what Run:ai built from the assets:

```bash
POD=$(kubectl -n runai-lab get pods -o name | grep lora-lab | head -1); echo $POD
kubectl -n runai-lab get $POD -o jsonpath='{.spec.schedulerName}{"\n"}'                     # runai-scheduler
kubectl -n runai-lab get $POD -o jsonpath='{range .spec.containers[*]}{.name}{": "}{.resources.limits}{"\n"}{end}'
kubectl -n runai-lab get $POD -o jsonpath='{range .spec.volumes[*]}{.name}{"\n"}{end}'       # the data sources
kubectl -n runai-lab exec $POD -- sh -c 'echo HF_TOKEN set: ${HF_TOKEN:+yes}; nvidia-smi -L'
kubectl -n runai-lab logs $POD | grep -i "is running at"
```

The pod requests one `nvidia.com/gpu`, mounts the work volume, sees one L40S and has `HF_TOKEN`, but the token's value appears nowhere in the workload spec.

## Connect to JupyterLab

In **Workload manager › Workloads**, select `lora-lab`, click **CONNECT**, and select **Jupyter**. JupyterLab opens in a new tab at `https://<domain>/lab/lora-lab/`. Accept the certificate warning if your browser shows it again.

## Copy the notebook to the work volume

The Git copy is fetched again each time the workspace starts, so work on a copy on the PVC. In JupyterLab, open **File › New › Terminal** and run:

```bash
cp -r "$(dirname "$(find /workspace/launchpad-labs -name lora-finetune.ipynb | head -1)")" /workspace/work/notebooks
ls /workspace/work/notebooks /workspace/work/notebooks/data
```

You see `lora-finetune.ipynb`, `runapy-automation.ipynb` (for the optional chapter), `make_dataset.py`, and `data/` with `triage-train.jsonl` (320 tickets) and `triage-eval.jsonl` (60 tickets).

## Fine-tune with LoRA

In the JupyterLab file browser, open **work › notebooks › lora-finetune.ipynb** and run the cells from top to bottom with **Shift+Enter**. The notebook explains each step. In short, it:

1. **Checks the workspace:** the L40S, the Run:ai project and workload names, `HF_TOKEN` and `HF_HOME`.
2. **Installs** Hugging Face Transformers, PEFT, Datasets and Accelerate (pinned versions).
3. **Loads** the triage dataset and Qwen2.5-1.5B-Instruct in bfloat16. The model, about 3 GB, downloads to `/workspace/work/hf-cache`.
4. **Measures the base model** on 60 held-out tickets: is the answer valid JSON, and do `component`, `severity` and `action` match the team's answer?
5. **Adds LoRA adapters** to the attention and MLP projections (rank 16, about 1% of the parameters) and trains for 3 epochs. Training takes a minute or two on one L40S.
6. **Measures again** and prints base and LoRA scores side by side.
7. **Saves the adapter** to `/workspace/work/adapters/triage-lora`, a few tens of megabytes.
8. Lets you **try your own ticket**.

The task is one a prompt alone cannot teach: the team's own first action for each symptom, and its own rule for severity. Expect the base model to produce plausible JSON with the wrong action text, and the fine-tuned model to match most held-out tickets on all three fields.

While step 5 runs, watch the GPU from the Run:ai UI (select `lora-lab` and open its metrics) or from the System Console:

```bash
kubectl -n runai-lab exec $POD -- nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total --format=csv
```

## Stop and resume

A workspace holds its GPU until you stop it. When you are done for now:

1. In **Workloads**, select `lora-lab` and click **STOP**. The pod is deleted and the GPU returns to the pool:

   ```bash
   kubectl -n runai-lab get pods
   kubectl get pods -A -o json | jq -r '.items[] | select(.spec.containers[].resources.limits["nvidia.com/gpu"]) | "\(.metadata.namespace)/\(.metadata.name)"' | sort -u
   ```

2. Click **START**. Run:ai schedules it again, the image is already on the node, and the work volume comes back with the model cache, the notebook copy and the adapter.
3. **CONNECT**, open **work › notebooks › lora-finetune.ipynb**, and run only section 9. It loads the base model from the cache and the adapter from the volume, without downloading or training again.

**Checkpoint:** the notebook printed base and LoRA scores, the adapter is in `/workspace/work/adapters/triage-lora`, and it reloaded after a stop and start. Continue to [Optional: Automate with runapy](06b-runapy.md), or go straight to [Clean up the environment](07-clean-up.md).
