# Fine-tune a Model with LoRA on NVIDIA Run:ai through SUSE AI Factory with NVIDIA

Install NVIDIA Run:ai, NVIDIA's GPU orchestration and scheduling platform, on your LaunchPad server with one click, then use it the way a data science team would: get a GPU from a project quota, keep secrets and data in reusable Run:ai assets, and fine-tune a language model with LoRA in a JupyterLab workspace.

SUSE AI Factory with NVIDIA 2.5.0 ships a prebuilt **NVIDIA RunAI** blueprint that installs the Run:ai control plane, the Run:ai cluster and their prerequisites in the right order. After the install, you follow Run:ai's five steps to run a workload:

![Project, Credential, Data Source, Create and run an interactive workload, Clean up the environment](assets/workload-steps.png)

Allow about 90–120 minutes, most of it waiting for images. You should be comfortable with Kubernetes and `kubectl`; no machine learning experience is needed, because the notebook explains each step. LaunchPad has installed the platform; Run:ai is yours to install, configure and evaluate.

## At a glance

| Item | Value |
| --- | --- |
| Duration | 90–120 minutes |
| Level | Intermediate (Kubernetes, `kubectl`, Rancher UI) |
| Environment | NVIDIA LaunchPad: SLES 16.1, single RKE2 node, 2 × NVIDIA L40S 48 GB |
| Platform | SUSE AI Factory with NVIDIA 2.5.0 (operator 2.5.0 or later), Rancher Prime, NVIDIA GPU Operator |
| Software | NVIDIA Run:ai 2.26 (`control-plane` and `runai-cluster` charts 2.26.50), installed by the bundled **NVIDIA RunAI 1.0.0** blueprint |
| Workload | JupyterLab on the NGC PyTorch container `nvcr.io/nvidia/pytorch:26.11-py3`, LoRA fine-tuning of Qwen2.5-1.5B-Instruct with Hugging Face Transformers and PEFT |
| You need | An NVIDIA NGC API key **entitled to Run:ai** (its charts and images are gated), SUSE Application Collection access, and a Hugging Face access token (read) |

## Learning objectives

1. Install Run:ai from a prebuilt blueprint, fitted to a cluster that already has some of its prerequisites.
2. Create a Run:ai **project** with a GPU quota.
3. Store a secret as a Run:ai **credential** and inject it into a workload as an environment variable.
4. Attach code from **Git** and persistent storage from a **PVC** as Run:ai data sources.
5. Create and run an interactive **workspace** with JupyterLab, and fine-tune a model with LoRA on the GPU Run:ai allocated.
6. Optionally, drive Run:ai from Python with runapy and a service account, and run the fine-tuning as a batch training.
7. Clean up workloads and assets, and remove Run:ai.

## Lab steps

| Step | What you will accomplish |
| --- | --- |
| [1. Plan and verify](01-plan.md) | Check hardware, storage, ingress, existing components and credentials against Run:ai's requirements. |
| [2. Install Run:ai](02-deploy.md) | Install the NVIDIA RunAI blueprint, follow the ordered rollout, and pass preflight. |
| [3. Project](03-project.md) | Log in, confirm the cluster is Connected, and create project `lab` with a GPU quota of 1. |
| [4. Credential](04-credential.md) | Store your Hugging Face token as a Run:ai credential. |
| [5. Data source](05-data-source.md) | Add the lab's Git repository and a persistent work volume. |
| [6. Create and run an interactive workload](06-workspace.md) | Start a JupyterLab workspace on one GPU and fine-tune a model with LoRA. |
| [Optional: Automate with runapy](06b-runapy.md) | Repeat the steps in Python with runapy, and submit the fine-tuning as a training workload through the Run:ai API. |
| [7. Clean up the environment](07-clean-up.md) | Delete the workspace and its assets, diagnose problems, and remove Run:ai. |

**GPUs and Lab 1.** Run:ai schedules the server's GPUs. If [Lab 1](../lab1-token-factory/overview.md) still holds both GPUs on this reservation, delete its workload first, or use a fresh reservation.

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
