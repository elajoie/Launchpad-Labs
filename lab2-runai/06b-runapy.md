# Optional: Automate with runapy

Everything you did in the Run:ai UI is a call to the Run:ai REST API, so it can be scripted from CI pipelines, schedulers or notebooks. [runapy](https://github.com/runai-professional-services/runapy) is a Python client for that API, maintained by the NVIDIA Run:ai Professional Services team. It is a community project, not part of the Run:ai product.

In this optional chapter you run a second notebook, `runapy-automation.ipynb`, from the `lora-lab` workspace. It walks the five steps in code:

| Step | What the notebook does |
| --- | --- |
| Project | Looks up project `lab`, its cluster and its GPU quota |
| Credential | Lists the project's credentials: `hf-token`, by name and type, never by value |
| Data source | Lists the data sources and finds the Kubernetes claim behind `lora-work` |
| Workload | Submits the LoRA fine-tuning as a **training** workload `lora-train`, follows its phase to Completed, and reads its scores from the work volume |
| Clean up | Deletes the training |

A training is the batch counterpart of a workspace: it runs a command to completion and releases its GPU. Here it runs `lora-finetune.ipynb` without a browser, using the model already cached on the work volume.

Allow about 20 minutes. You need the `lora-lab` workspace from chapter 6, running, with the notebooks copied to `/workspace/work/notebooks`.

## Create a service account

Scripts authenticate as a **service account**, not as you.

1. In the Run:ai UI, open **Access › Service accounts** and click **+NEW SERVICE ACCOUNT**.
2. **Name:** `lab-automation`. Click **CREATE**.
3. Copy the **Client ID** and **Client secret**. Run:ai shows the secret only once.
4. Click **ADD ACCESS RULES**, then **+ACCESS RULE**. **Role:** **L1 researcher**. **Scope:** project `lab`. Click **SAVE RULE**, then **CLOSE**.

L1 researcher can read the project's assets and create and delete workloads in it, and nothing outside it.

## Give the workspace the Run:ai CA

The notebook calls the Run:ai API over HTTPS. Run:ai's certificate comes from its own CA, so copy that CA to the work volume, where the notebook expects it. In the System Console:

```bash
kubectl -n runai-backend get secret runai-backend-tls -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/runai-ca.crt
head -1 /tmp/runai-ca.crt                     # -----BEGIN CERTIFICATE-----

POD=$(kubectl -n runai-lab get pods -o name | grep lora-lab | head -1)
kubectl cp /tmp/runai-ca.crt runai-lab/${POD#pod/}:/workspace/work/runai-ca.crt

DOMAIN=$(kubectl -n runai-backend get cm runai-install-info -o jsonpath='{.data.domain}'); echo https://$DOMAIN
kubectl -n runai-lab exec $POD -- python3 -c "import ssl, urllib.request as u; print(u.urlopen('https://$DOMAIN', context=ssl.create_default_context(cafile='/workspace/work/runai-ca.crt')).status)"
```

If `head` prints nothing, the issuer put no `ca.crt` in that Secret; the same CA is in Secret `runai-ca-cert` in namespace `runai` (`kubectl -n runai get secret runai-ca-cert -o yaml` shows its key).

The last command checks from inside the workspace that the Run:ai address resolves, is reachable and is trusted with that CA: it prints `200`. A certificate error means the wrong CA; a timeout or name error means no connection. See the table at the end.

Keep the `https://` address it printed: the notebook asks for it.

## Run the notebook

In JupyterLab, open **work › notebooks › runapy-automation.ipynb** and run the cells from top to bottom. When asked, enter the Run:ai address, the client ID and the client secret. The secret prompt hides what you type, and nothing is saved in the notebook.

Two details in the notebook are worth knowing:

- **The runapy version.** runapy releases follow the control plane version, so `1.226.x` matches Run:ai 2.26. The notebook pins **1.224.0**, because the 1.225–1.227 packages on PyPI fail to import on the image's Python 3.12. The endpoints it uses are the same `/api/v1` calls in 2.26.
- **The token request.** Run:ai 2.26 issues API tokens with the `client_credentials` grant. runapy 1.224.0 requests tokens in an older format, so the notebook subclasses its API client to replace that one request.

While the training runs, watch where it lands:

```bash
kubectl -n runai-lab get pods -o wide
kubectl get pods -A -o json | jq -r '.items[] | select(.spec.containers[].resources.limits["nvidia.com/gpu"]) | "\(.metadata.namespace)/\(.metadata.name)"' | sort -u
```

With `lora-lab` still holding the project's one guaranteed GPU, Run:ai places `lora-train` on the second L40S **over quota**. In the Run:ai UI, both appear in **Workload manager › Workloads**: one Workspace, one Training. Trainings are preemptible, so if another project needed its guaranteed GPU, Run:ai could stop the training; the workspace would keep running.

When the training completes, the notebook prints the same base-versus-LoRA table as your interactive run. It came from a separate run, on another GPU, saved as `/workspace/work/adapters/triage-lora-batch` next to your `triage-lora` adapter.

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `pip install runapy` fails | No egress to `pypi.org` | Check egress from the workspace |
| `SyntaxError` or `NameError: name 'UUID' is not defined` on import | A runapy release newer than 1.224.0 | Install `runapy==1.224.0` and restart the kernel |
| `SSLCertVerificationError` | `/workspace/work/runai-ca.crt` is missing, empty or the wrong CA | Copy the CA again; check it starts with `-----BEGIN CERTIFICATE-----` |
| Connection refused, timeout or name error, in the check or the notebook | The pod cannot resolve `sslip.io` names or reach the node IP | Check `nslookup runai.<node-ip>.sslip.io` from the pod and the cluster's DNS forwarding |
| `Token request failed with HTTP 401` | Wrong client ID or secret | Regenerate the secret under **Access › Service accounts** |
| `403` on a later call | The service account has no access rule on project `lab` | Add the L1 researcher rule with scope `lab` |
| `401` on a later call | The API token expired | Run the connect cell again |
| `lora-train` stays **Pending** | Both GPUs are busy | Stop `lora-lab` or another GPU workload |
| `lora-train` ends **Failed** | Usually the notebook failed inside the job | `kubectl -n runai-lab logs <lora-train pod>`; open `/workspace/work/runs/lora-train-executed.ipynb` if it exists |

**Checkpoint:** the training `lora-train` completed, the notebook printed its scores, and `/workspace/work/adapters/triage-lora-batch` exists. Continue to [Clean up the environment](07-clean-up.md), which also removes the service account.
