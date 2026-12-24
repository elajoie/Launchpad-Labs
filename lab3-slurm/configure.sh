#!/usr/bin/env bash
# Size the Lab 3 Slurm cluster before installing the blueprint.
#
#   ./configure.sh WORKERS GPUS_PER_WORKER [CPUS_PER_WORKER] [MEMORY_GI_PER_WORKER] [--no-bind]
#   ./configure.sh per-node [--no-bind]
#
#   ./configure.sh 2 1        default: two Slurm nodes with one GPU each (multi-node jobs)
#   ./configure.sh 1 1        a single GPU: one Slurm node with one GPU
#   ./configure.sh 1 2        one Slurm node with two GPUs (multi-GPU on one node)
#   ./configure.sh per-node   one Slurm node per GPU server with all its GPUs (VMs, bare metal)
#
# Run it in your working copy (~/lab3). It rewrites the lines marked "lab-size" and
# "lab-bind" in blueprints/slurm-gpu-*.yaml and writes jobs/cluster.env, which the job
# scripts and the guide's commands read. CPUs and memory default to 6 and 24 GiB per GPU.
# GPU binding (gres.conf AutoDetect=nvidia, cgroup ConstrainDevices) is on unless you pass
# --no-bind. Run it again to change the size; apply the blueprint after the last run.
set -euo pipefail
cd "$(dirname "$0")"

usage() { sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
BIND=on ARGS=()
for a in "$@"; do
  case "$a" in
    --no-bind) BIND=off ;;
    --bind)    BIND=on ;;
    -h|--help) usage ;;
    *)         ARGS+=("$a") ;;
  esac
done
set -- "${ARGS[@]+"${ARGS[@]}"}"

# GPUs per Kubernetes node that has any, one line each, when kubectl works.
node_gpus() {
  command -v kubectl >/dev/null 2>&1 || return 0
  kubectl get nodes -o jsonpath='{range .items[*]}{.status.allocatable.nvidia\.com/gpu}{"\n"}{end}' 2>/dev/null \
    | awk '$1 > 0' || true
}
GPU_NODES=$(node_gpus)

if [ "${1:-}" = "per-node" ]; then
  [ -n "$GPU_NODES" ] || { echo "error: per-node needs kubectl and nodes with allocatable nvidia.com/gpu" >&2; exit 1; }
  WORKERS=$(echo "$GPU_NODES" | wc -l)
  GPUS=$(echo "$GPU_NODES" | sort -n | head -1)    # the smallest GPU server sets the size
  shift
else
  [ $# -ge 2 ] || usage
  WORKERS=$1 GPUS=$2
  shift 2
fi
CPUS=${1:-$((6 * GPUS))} MEM=${2:-$((24 * GPUS))}
for v in "$WORKERS" "$GPUS" "$CPUS" "$MEM"; do
  [[ "$v" =~ ^[1-9][0-9]*$ ]] || { echo "error: '$v' is not a positive whole number" >&2; usage; }
done
TOTAL=$((WORKERS * GPUS))

# Compare with what the cluster can give, and decide whether slurmd pods must share nodes.
# Without kubectl, assume one GPU server (LaunchPad): pods share it.
OVERSUBSCRIBE=true
if [ -n "$GPU_NODES" ]; then
  ALLOC=$(echo "$GPU_NODES" | awk '{s += $1} END {print s + 0}')
  MAXNODE=$(echo "$GPU_NODES" | sort -n | tail -1)
  FIT=$(echo "$GPU_NODES" | awk -v g="$GPUS" '$1 >= g' | wc -l)   # servers that hold one worker
  [ "$TOTAL" -le "$ALLOC" ] || { echo "error: $TOTAL GPUs requested, the cluster has $ALLOC allocatable" >&2; exit 1; }
  [ "$GPUS" -le "$MAXNODE" ] || { echo "error: $GPUS GPUs per worker, the largest node has $MAXNODE" >&2; exit 1; }
  [ "$WORKERS" -le "$FIT" ] && OVERSUBSCRIBE=false
  echo "Cluster: $(echo "$GPU_NODES" | wc -l) GPU node(s), $ALLOC allocatable GPUs; this size uses $TOTAL."
fi

for f in blueprints/slurm-gpu-*.yaml; do
  sed -i -E \
    -e "s/(replicas: )[0-9]+( +# lab-size: WORKERS)/\1$WORKERS\2/" \
    -e "s/(oversubscribeNode: )(true|false)( +# lab-size: OVERSUBSCRIBE)/\1$OVERSUBSCRIBE\3/" \
    -e "s/(nvidia\.com\/gpu: )[0-9]+( +# lab-size: GPUS_PER_WORKER)/\1$GPUS\2/" \
    -e "s/(cpu: \")[0-9]+(\" +# lab-size: CPUS_PER_WORKER)/\1$CPUS\2/" \
    -e "s/(memory: )[0-9]+Gi( +# lab-size: MEMORY_PER_WORKER)/\1${MEM}Gi\2/" \
    -e "s/(- gpu:)[0-9]+( +# lab-size: GPUS_PER_WORKER)/\1$GPUS\2/" \
    "$f"
  # GPU binding: "lab-bind" lines are active, or commented out with "#~ ".
  if [ "$BIND" = on ]; then
    sed -i -E 's/^( *)#~ (.*# lab-bind)$/\1\2/' "$f"
  else
    sed -i -E '/^ *#~ /!s/^( *)(.*# lab-bind)$/\1#~ \2/' "$f"
  fi
  [ "$(grep -c '# lab-size:' "$f")" -eq 6 ] || { echo "error: $f lost its lab-size markers" >&2; exit 1; }
  [ "$(grep -c '# lab-bind' "$f")" -eq 6 ] || { echo "error: $f lost its lab-bind markers" >&2; exit 1; }
done

cat > jobs/cluster.env <<EOF
# Written by configure.sh. Sourced by the job scripts and the guide's commands.
export WORKERS=$WORKERS
export GPUS_PER_WORKER=$GPUS
export TOTAL_GPUS=$TOTAL
export GPU_BINDING=$BIND
EOF

echo "Slurm nodes: $WORKERS (l40s-0 … l40s-$((WORKERS - 1))), each ${GPUS} GPU(s), ${CPUS} CPUs, ${MEM} GiB"
echo "GPU binding: $BIND; slurmd pods share Kubernetes nodes: $OVERSUBSCRIBE"
grep -n -E '# lab-(size|bind)' blueprints/slurm-gpu-1.0.0.yaml | sed -E 's/ *# lab-(size|bind).*//'
[ "$WORKERS" -ge 2 ] || echo "Note: with one worker, the guide's multi-node and drain steps run on one node or are skipped."
if [ "$BIND" = on ] && [ "$OVERSUBSCRIBE" = true ] && [ "$WORKERS" -gt 1 ]; then
  echo "Note: several slurmd pods share a GPU server. Binding needs each pod to see only its own GPUs;"
  echo "      chapter 2 checks this. If a pod sees all GPUs, use per-node or rerun with --no-bind."
fi
