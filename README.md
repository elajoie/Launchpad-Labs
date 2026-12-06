# Token Factory lab – SUSE AI Factory operator 2.4.x edition

Operator 2.4.x Blueprints accept only `chartName`, `chartRepo`, `chartVersion`,
`releaseName`, `targetNamespace`, `values` and `vendor` per component.
`dependsOn`, `kustomize` and the built-in `aif-overlay` chart arrive in 2.5.0.
This edition replaces them with:

* a separate **NVIDIA Dynamo Platform** blueprint, installed first (replaces `dependsOn`)
* a small Helm chart, `dynamo-token-factory-graph`, served from this Git repo
  through a Rancher ClusterRepo (replaces `aif-overlay` + `kustomize`)

## Layout

    charts/dynamo-token-factory-graph/   DGD + model-cache PVC; mode: disagg | agg
    blueprints/dynamo-platform-1.7.0.yaml
    blueprints/dynamo-token-factory-2gpu-1.0.0.yaml   disagg: 1 prefill + 1 decode
    blueprints/dynamo-token-factory-2gpu-1.1.0.yaml   agg: 2 workers, KV routing
    clusterrepo.yaml

## Steps

    # 0. Check the chart renders (on any machine with helm)
    helm template t charts/dynamo-token-factory-graph
    helm template t charts/dynamo-token-factory-graph --set mode=agg

    # 1. Push this directory to a public Git repo, set gitRepo in clusterrepo.yaml
    kubectl apply -f clusterrepo.yaml
    kubectl get clusterrepo token-factory-charts     # wait for Downloaded / no error

    # 2. Dynamo operator first
    kubectl apply -f blueprints/dynamo-platform-1.7.0.yaml
    #    Rancher: SUSE AI Factory > Blueprints > NVIDIA Dynamo Platform > Install
    #    (namespace dynamo-system). Wait for Active, then:
    kubectl get crd dynamographdeployments.nvidia.com

    # 3. Token factory (secrets from Part 2 of the lab must exist)
    kubectl apply -f blueprints/dynamo-token-factory-2gpu-1.0.0.yaml
    #    Rancher: Install into namespace token-factory

LiteLLM may start before the Dynamo workers are Ready. It returns errors for
`qwen3-8b` until the frontend is serving, then works without a restart.
