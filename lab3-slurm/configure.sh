#!/usr/bin/env bash
# Size the Lab 3 Slurm cluster before installing the blueprint.
#
#   ./configure.sh WORKERS GPUS_PER_WORKER [CPUS_PER_WORKER] [MEMORY_GI_PER_WORKER]
#
#   ./configure.sh 2 1      default: two Slurm nodes with one GPU each (multi-node jobs)
#   ./configure.sh 1 1      single-GPU QA: one Slurm node with one GPU
#   ./configure.sh 1 2      one Slurm node with two GPUs (multi-GPU on one node)
#
# Run it in your working copy (~/lab3). It rewrites the lines marked "lab-size" in
# blueprints/slurm-gpu-*.yaml and writes jobs/cluster.env, which the job scripts and
# the guide's commands read. CPUs and memory default to 6 and 24 GiB per GPU.
# Run it again to change the size; apply the blueprint after the last run.
set -euo pipefail
cd "$(dirname "$0")"

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
[ $# -ge 2 ] || usage
WORKERS=$1 GPUS=$2
CPUS=${3:-$((6 * GPUS))} MEM=${4:-$((24 * GPUS))}
for v in "$WORKERS" "$GPUS" "$CPUS" "$MEM"; do
  [[ "$v" =~ ^[1-9][0-9]*$ ]] || { echo "error: '$v' is not a positive whole number" >&2; usage; }
done
TOTAL=$((WORKERS * GPUS))

# Compare with what the cluster can give, when kubectl is available.
if command -v kubectl >/dev/null 2>&1; then
  ALLOC=$(kubectl get nodes -o jsonpath='{range .items[*]}{.status.allocatable.nvidia\.com/gpu}{"\n"}{end}' 2>/dev/null \
          | awk '{s += $1} END {print s + 0}')
  MAXNODE=$(kubectl get nodes -o jsonpath='{range .items[*]}{.status.allocatable.nvidia\.com/gpu}{"\n"}{end}' 2>/dev/null \
          | sort -n | tail -1)
  if [ "${ALLOC:-0}" -gt 0 ]; then
    [ "$TOTAL" -le "$ALLOC" ] || { echo "error: $TOTAL GPUs requested, the cluster has $ALLOC allocatable" >&2; exit 1; }
    [ "$GPUS" -le "${MAXNODE:-0}" ] || { echo "error: $GPUS GPUs per worker, the largest node has $MAXNODE" >&2; exit 1; }
    echo "Cluster: $ALLOC allocatable GPUs; this size uses $TOTAL."
  fi
fi

for f in blueprints/slurm-gpu-*.yaml; do
  sed -i -E \
    -e "s/(replicas: )[0-9]+( +# lab-size: WORKERS)/\1$WORKERS\2/" \
    -e "s/(nvidia\.com\/gpu: )[0-9]+( +# lab-size: GPUS_PER_WORKER)/\1$GPUS\2/" \
    -e "s/(cpu: \")[0-9]+(\" +# lab-size: CPUS_PER_WORKER)/\1$CPUS\2/" \
    -e "s/(memory: )[0-9]+Gi( +# lab-size: MEMORY_PER_WORKER)/\1${MEM}Gi\2/" \
    -e "s/(- gpu:)[0-9]+( +# lab-size: GPUS_PER_WORKER)/\1$GPUS\2/" \
    "$f"
  [ "$(grep -c '# lab-size:' "$f")" -eq 5 ] || { echo "error: $f lost its lab-size markers" >&2; exit 1; }
done

cat > jobs/cluster.env <<EOF
# Written by configure.sh. Sourced by the job scripts and the guide's commands.
export WORKERS=$WORKERS
export GPUS_PER_WORKER=$GPUS
export TOTAL_GPUS=$TOTAL
EOF

echo "Slurm nodes: $WORKERS (l40s-0 … l40s-$((WORKERS - 1))), each ${GPUS} GPU(s), ${CPUS} CPUs, ${MEM} GiB"
grep -n '# lab-size:' blueprints/slurm-gpu-1.0.0.yaml | sed 's/ *# lab-size.*//'
[ "$WORKERS" -ge 2 ] || echo "Note: with one worker, the guide's multi-node and drain steps run on one node or are skipped."
