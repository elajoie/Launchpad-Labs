{{- define "tf.workerSpec" -}}
podTemplate:
  spec:
    volumes:
    - name: model-cache
      persistentVolumeClaim:
        claimName: model-cache
    containers:
    - name: main
      image: {{ .root.Values.image }}
      workingDir: /workspace/examples/backends/vllm
      command: ["python3", "-m", "dynamo.vllm"]
      args:
      - --model
      - {{ .root.Values.model | quote }}
      - --max-model-len
      - {{ .root.Values.maxModelLen | quote }}
      {{- with .extraArgs }}
      {{- toYaml . | nindent 6 }}
      {{- end }}
      env:
      - name: HF_HOME
        value: /model-cache
      {{- with .root.Values.ucxTls }}
      # UCX transports for NIXL KV transfer. "^ib" skips InfiniBand/RDMA, which
      # needs unlimited locked memory; single-node transfers use CUDA IPC/copy.
      - name: UCX_TLS
        value: {{ . | quote }}
      {{- end }}
      envFrom:
      - secretRef:
          name: {{ .root.Values.hfTokenSecret }}
      volumeMounts:
      - name: model-cache
        mountPath: /model-cache
      resources:
        limits:
          nvidia.com/gpu: "1"
        requests:
          ephemeral-storage: 10Gi
{{- end }}
