# Run Multi-Node GPU Jobs with Slurm on Kubernetes through SUSE AI Factory with NVIDIA

Slurm is the scheduler most HPC and AI training clusters run on: users log in, write a batch script, and ask for nodes and GPUs. Kubernetes is where most AI platforms run. **Slinky**, the open source Slurm-on-Kubernetes toolkit developed by SchedMD (now part of NVIDIA), runs a real Slurm cluster on Kubernetes, and SUSE Application Collection ships it as supported charts.

In this lab you package those charts as a SUSE AI Factory blueprint, install a Slurm cluster whose Slurm nodes own the NVIDIA L40S GPUs, by default two nodes with one GPU each, and use it the way a research team would: from a login node, with `srun`, `sbatch` and `squeue`. You finish by fine-tuning a model with LoRA across every GPU, with PyTorch data parallelism over NCCL, the same task you ran interactively under Run:ai in [Lab 2](../lab2-runai/overview.md).

![How the lab's components fit together on one LaunchPad server](assets/slurm-architecture.png)

Allow about 90–120 minutes. You should be comfortable with Kubernetes and `kubectl`; no Slurm experience is needed.

## At a glance

| Item | Value |
| --- | --- |
| Duration | 90–120 minutes |
| Level | Intermediate (Kubernetes, `kubectl`, a Linux shell) |
| Environment | NVIDIA LaunchPad: SLES 16.1, single RKE2 node, 2 × NVIDIA L40S 48 GB |
| Platform | SUSE AI Factory with NVIDIA 2.5.0 (operator 2.5.0 or later), Rancher Prime, NVIDIA GPU Operator, cert-manager |
| Software | Slurm 26.05.6 with Slinky: `slurm-operator` and `slurm` charts 1.3.0 from SUSE Application Collection |
| Workload | PyTorch 2.9 data-parallel LoRA fine-tuning of Qwen2.5-1.5B-Instruct across two Slurm nodes |
| You need | SUSE Application Collection access with the SUSE AI subscription (Slurm Operator) and Prime (Slurm Cluster) |

## Learning objectives

1. Explain how Slinky maps Slurm onto Kubernetes: a controller pod, NodeSets of `slurmd` pods, a login pod and the REST API.
2. Package Application Collection charts as a SUSE AI Factory blueprint with an install order.
3. Turn Kubernetes GPUs into Slurm GPU resources (GRES) and partitions.
4. Submit, watch and cancel Slurm jobs, and see how Slurm queues work that does not fit.
5. Run a multi-node PyTorch job with `sbatch`, `srun` and `torchrun`, and compare one GPU with all of them.
6. Operate the cluster: drain a node, scale a NodeSet, call the Slurm REST API, and upgrade the blueprint.

## Lab steps

| Step | What you will accomplish |
| --- | --- |
| [1. Plan and verify](01-plan.md) | Understand the architecture, check the server, and give AI Factory your registry credentials. |
| [2. Deploy Slurm](02-deploy.md) | Register the blueprint, install it, and watch the operator build the cluster. |
| [3. First jobs](03-first-jobs.md) | Log in, inspect nodes and GPUs, and run interactive and batch jobs. |
| [4. Multi-node training](04-train.md) | Build a shared Python environment and fine-tune with LoRA on one GPU, then on all of them. |
| [5. Operate](05-operate.md) | Drain and scale nodes, use the REST API, and upgrade to blueprint 1.1.0. |
| [6. Clean up](06-clean-up.md) | Remove the workload and its data, and diagnose problems. |

**GPUs and the other labs.** By default Slurm takes both GPUs; chapter 2 shows how to size it to one GPU instead, for example for a quick test. If Lab 1 or Lab 2 still holds GPUs on this reservation, delete those workloads first, or use a fresh reservation.

## Open your environment

Your SUSE AI Factory environment is installed. Open
[Rancher Prime](https://16ff63d8-0835-2752-71d4-37076056f8db-in-k8s-rancher.apps.launchpad.nvidia.com/) to manage it,
then connect your own SUSE account to access applications and private images.

## First Rancher login

Open the Rancher link above and sign in as `admin`. For this first login only,
open the System Console and run the following command to display Rancher's
one-time password:

```bash
kubectl -n cattle-system get secret bootstrap-secret -o jsonpath='{.data.bootstrapPassword}' | base64 --decode; echo
```

Rancher then asks you to choose your own admin password. Use the public Rancher
URL shown above when it asks for a server URL. Your Rancher password is separate
from the SUSE Application Collection token used below.

## Bring your own token

LaunchPad installs AI Factory, but does not leave its setup token in your
cluster. To browse SUSE applications and pull private images, connect your own
SUSE Application Collection account. You can use the same token in both places
below. Your account needs access to the applications you choose.

### 1. Get your token

Sign in to [SUSE Application Collection](https://apps.rancher.io/) with your
SUSE account and [create an access token](https://docs.apps.rancher.io/get-started/authentication/).
Keep your username and token handy. This is not your Rancher login password.

### 2. Connect the AI Factory catalog

In Rancher, open **local → Storage → Secrets → Create → Opaque**. Choose
namespace **aif-operator** and name the Secret **customer-application-collection**.
Add **user** = your Application Collection username and **token** = your token.

Then open **SUSE AI Factory → Settings → SUSE Application Collection**. Choose
**customer-application-collection**, select the **user** and **token** keys,
select **Test**, then **Apply**. Open **SUSE AI Factory → Apps → SUSE AI Library**
and select **Refresh** to see the applications your account can access.

### 3. Enable private image pulls

In **local → Storage → Secrets → Create → Registry**, create a Secret named
**application-collection** in namespace **cert-manager**. Enter
**dp.apps.rancher.io** as the registry, plus the same username and token. This
lets cert-manager download its image again after a restart or upgrade.

For any application that pulls private Application Collection images, create
the same Registry Secret in that application's namespace and select it as the
image pull Secret for the workload. A Secret in one namespace does not cover
another namespace.

If you also use SUSE Registry content, get its separate registration code from
[SUSE Customer Center](https://scc.suse.com/) and follow
[SUSE's SUSE Registry setup](https://documentation.suse.com/en-us/suse-ai-factory/latest/html/AI-Factory-deployment/ai-factory-post-deployment.html).
Rancher Prime registration also uses a separate subscription code.

When you rotate your Application Collection token, update both Secrets and any
workload Registry Secrets. Before sharing this environment, remove your Secrets
and revoke the token in Application Collection.
