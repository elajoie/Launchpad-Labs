# Sourced by the lab's batch scripts: the shared Python environment and model cache.
export PATH=/shared/venv/bin:$PATH
export HF_HOME=/shared/hf-cache
export HF_HUB_OFFLINE=1            # the setup job already downloaded the model
export TOKENIZERS_PARALLELISM=false
