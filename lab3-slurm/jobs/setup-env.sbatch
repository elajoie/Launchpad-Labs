#!/bin/bash
#SBATCH --job-name=setup-env
#SBATCH --partition=l40s
#SBATCH --nodes=1
#SBATCH --gres=gpu:1
#SBATCH --time=01:00:00
#SBATCH --output=/shared/jobs/logs/%x-%j.out

# Builds the software every training job uses, once, on the shared volume:
#   /shared/uv      the uv package manager
#   /shared/venv    Python 3.12 with PyTorch (CUDA 12.8 wheels) and Hugging Face libraries
#   /shared/hf-cache  Qwen2.5-1.5B-Instruct
# The slurmd image stays as SUSE ships it. Runs on a GPU node so it can test CUDA.
set -euo pipefail
export UV_INSTALL_DIR=/shared/uv UV_PYTHON_INSTALL_DIR=/shared/python UV_CACHE_DIR=/shared/uv-cache UV_LINK_MODE=copy
export HF_HOME=/shared/hf-cache
UV_VERSION=0.14.0

echo "== $HOSTNAME: $(nvidia-smi -L)"
# The slurmd image has no curl or tar, but it has the system python3 (3.6 on SLES 15 SP7):
# download and unpack uv with its standard library.
if [ ! -x /shared/uv/uv ]; then
  mkdir -p /shared/uv
  python3 - "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-x86_64-unknown-linux-gnu.tar.gz" /shared/uv <<'PY'
import io, os, sys, tarfile, urllib.request
url, dest = sys.argv[1], sys.argv[2]
data = urllib.request.urlopen(url, timeout=120).read()
with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as tar:
    for m in tar.getmembers():
        name = m.name.split("/", 1)[1] if "/" in m.name else ""   # like tar --strip-components=1
        if not name or not m.isfile():
            continue
        target = os.path.join(dest, os.path.basename(name))
        with open(target, "wb") as out:
            out.write(tar.extractfile(m).read())
        os.chmod(target, 0o755)
print("uv unpacked into", dest)
PY
fi
UV=/shared/uv/uv
$UV --version

[ -x /shared/venv/bin/python ] || $UV venv --python 3.12 /shared/venv
$UV pip install --python /shared/venv/bin/python --index-url https://download.pytorch.org/whl/cu128 torch==2.9.1
$UV pip install --python /shared/venv/bin/python \
  transformers==5.27.1 peft==0.22.0 datasets==5.2.0 accelerate==1.16.0

/shared/venv/bin/python - <<'PY'
import torch, transformers, peft
print("torch", torch.__version__, "CUDA", torch.version.cuda, "| transformers", transformers.__version__, "| peft", peft.__version__)
print("GPU:", torch.cuda.get_device_name(0))
from huggingface_hub import snapshot_download
print("model cached at", snapshot_download("Qwen/Qwen2.5-1.5B-Instruct"))
PY
echo "== environment ready"
