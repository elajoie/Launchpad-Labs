#!/bin/bash
#SBATCH --job-name=hello
#SBATCH --partition=l40s
#SBATCH --nodes=2
#SBATCH --ntasks-per-node=1
#SBATCH --gres=gpu:1
#SBATCH --time=00:05:00
#SBATCH --output=/shared/jobs/logs/%x-%j.out

# One task on each Slurm node (two by default; sbatch --nodes=$WORKERS overrides it). Each prints where it runs and the GPU it sees.
echo "Job $SLURM_JOB_ID: $SLURM_NNODES nodes ($SLURM_JOB_NODELIST), partition $SLURM_JOB_PARTITION"
srun bash -c 'source /shared/jobs/node.sh; echo "task $SLURM_PROCID on $HOSTNAME ($(pod_ip)): $(nvidia-smi -L)"'
