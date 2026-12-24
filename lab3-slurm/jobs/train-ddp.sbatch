#!/bin/bash
#SBATCH --job-name=lora-ddp
#SBATCH --partition=l40s
#SBATCH --nodes=2
#SBATCH --ntasks-per-node=1
#SBATCH --gres=gpu:1
#SBATCH --cpus-per-task=4
#SBATCH --time=00:30:00
#SBATCH --output=/shared/jobs/logs/%x-%j.out

# Data-parallel LoRA fine-tuning: one torchrun agent per Slurm node, one process per GPU it sees.
# Size it to the cluster at submit time: sbatch --nodes=$WORKERS --gres=gpu:$GPUS_PER_WORKER train-ddp.sbatch
# With GPU binding (the default, see configure.sh) each node's processes see only the job's GPUs.
# NPROC=N caps the processes per node; needed with --no-bind, where a job sees all GPUs of a node.
set -euo pipefail
source /shared/jobs/env.sh

# The first node of the allocation hosts the rendezvous.
head_node=$(scontrol show hostnames "$SLURM_JOB_NODELIST" | head -n1)
export MASTER_ADDR=$(srun --nodes=1 --ntasks=1 -w "$head_node" hostname -i | awk '{print $1}')
export MASTER_PORT=29500

# The Slurm nodes are pods: NCCL talks over the pod network (TCP sockets), not
# InfiniBand. GPU peer-to-peer and shared memory are off too: the L40S cards have no
# NVLink, and pods get only a small /dev/shm, so GPUs in one pod also use sockets.
export NCCL_SOCKET_IFNAME=eth0 NCCL_IB_DISABLE=1 NCCL_P2P_DISABLE=1 NCCL_SHM_DISABLE=1 NCCL_DEBUG=WARN

echo "Job $SLURM_JOB_ID: $SLURM_NNODES node(s) $SLURM_JOB_NODELIST, rendezvous $MASTER_ADDR:$MASTER_PORT"
srun torchrun \
  --nnodes="$SLURM_NNODES" --nproc_per_node="${NPROC:-gpu}" \
  --rdzv_id="$SLURM_JOB_ID" --rdzv_backend=c10d --rdzv_endpoint="$MASTER_ADDR:$MASTER_PORT" \
  /shared/jobs/train_lora_ddp.py --run-name "${SLURM_JOB_NAME}-${SLURM_JOB_ID}-n${SLURM_NNODES}"
