# Run GPU Workloads with NVIDIA Run:ai through SUSE AI Factory with NVIDIA

Install NVIDIA Run:ai, NVIDIA's GPU orchestration and scheduling platform, on your LaunchPad server with one click. SUSE AI Factory with NVIDIA 2.5.0 ships a prebuilt **NVIDIA RunAI** blueprint that installs the Run:ai control plane, the Run:ai cluster and their prerequisites in the right order. You will check the server against Run:ai's requirements, install the blueprint, log in, and schedule a GPU workload through Run:ai.

Allow about 60–90 minutes, most of it waiting for images. You should be comfortable with Kubernetes and `kubectl`. LaunchPad has installed the platform; Run:ai is yours to install, configure and evaluate.

## At a glance

| Item | Value |
| --- | --- |
| Duration | 60–90 minutes |
| Level | Intermediate (Kubernetes, `kubectl`, Rancher UI) |
| Environment | NVIDIA LaunchPad: SLES 16.1, single RKE2 node, 2 × NVIDIA L40S 48 GB |
| Platform | SUSE AI Factory with NVIDIA 2.5.0 (operator 2.5.0 or later), Rancher Prime, NVIDIA GPU Operator |
| Software | NVIDIA Run:ai 2.26 (`control-plane` and `runai-cluster` charts 2.26.50), installed by the bundled **NVIDIA RunAI 1.0.0** blueprint |
| You need | An NVIDIA NGC API key **entitled to Run:ai** (its charts and images are gated), and SUSE Application Collection access |

## Learning objectives

1. Explain what the NVIDIA RunAI blueprint installs and in which order, using `dependsOn`.
2. Fit a prebuilt blueprint to an existing cluster by unticking components it already has.
3. Read Run:ai's preflight results and fix what they report.
4. Log in to Run:ai, confirm the cluster is Connected, and create a project with a GPU quota.
5. Schedule a GPU workload with the Run:ai scheduler.

## Lab steps

| Step | What you will accomplish |
| --- | --- |
| [1. Plan and verify](01-plan.md) | Check hardware, storage, ingress, existing components and credentials against Run:ai's requirements. |
| [2. Install Run:ai](02-deploy.md) | Install the NVIDIA RunAI blueprint, follow the ordered rollout, and pass preflight. |
| [3. Run a GPU workload](03-use.md) | Log in, confirm the cluster is Connected, create a project and run a GPU job. |
| [4. Operate and clean up](04-operate.md) | Diagnose common problems, uninstall, and start clean. |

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
