# 4. Credential

Notebooks need secrets: an API token, a registry password, cloud keys. Pasting them into code or a container command exposes them in notebooks, logs and workload specs. Run:ai keeps them as **credentials**: workload assets backed by a Kubernetes Secret that the platform injects into workloads, without the person submitting the workload ever seeing the value.

Run:ai has four credential types:

| Type | Typical use |
| --- | --- |
| Docker registry | Pull images from a private registry |
| Access key | S3 data sources |
| Username & password | Private Git data sources over HTTPS |
| Generic secret | Any key/value secret, injected as environment variables or mounted as files |

You need a **Generic secret** for your Hugging Face token.

## Create the credential

1. In the Run:ai UI, open **Workload manager › Credentials** and click **+NEW CREDENTIAL**, then **Generic secret**.
2. **Scope:** project `lab`. Only workloads in this project can use it.
3. **Name:** `hf-token`. **Description:** `Hugging Face read token`.
4. Select **New secret**.
5. **Secret format:** **Key(s) & value(s)**. Enter key `HF_TOKEN` and your Hugging Face token as the value.
6. Click **CREATE CREDENTIAL**. Wait for the status to show it was created in the scope.

Run:ai created a Kubernetes Secret in the project namespace:

```bash
kubectl -n runai-lab get secrets
```

The value is in that Secret, so anyone who can read Secrets in `runai-lab` can read the token. Restrict Kubernetes access to project namespaces the same way you restrict Run:ai roles.

You attach the credential to the workload in chapter 6, as the environment variable `HF_TOKEN`. Hugging Face libraries read that variable automatically.

**Checkpoint:** credential `hf-token` exists in project `lab`. Continue to [Data source](05-data-source.md).
