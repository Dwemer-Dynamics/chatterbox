#!/bin/bash

set -e  # Exit immediately if a command fails
export PIP_NO_CACHE_DIR=1
export PIP_DISABLE_PIP_VERSION_CHECK=1

BASE_DIR="/home/dwemer"
REPO_URL="https://github.com/Dwemer-Dynamics/chatterbox"
REPO_DIR="$BASE_DIR/chatterbox"
VENV_DIR="$REPO_DIR/venv"
PORT_FILE="$REPO_DIR/.dwemerdistro-port"
FRESH_INSTALL=0

if [ ! -d "$VENV_DIR" ]; then
    FRESH_INSTALL=1
fi

echo "=== CHIM Chatterbox setup ==="

# Ensure base directory exists
mkdir -p "$BASE_DIR"
cd "$BASE_DIR"

# Clone or update repository
if [ ! -d "$REPO_DIR" ]; then
    echo "Cloning Chatterbox repository..."
    git clone --depth 1 "$REPO_URL"
else
    echo "Repository already exists, pulling latest changes..."
    cd "$REPO_DIR"
    git pull
fi

cd "$REPO_DIR"

# Existing installs stay on the historical shared port unless the user has
# explicitly migrated them. Fresh installs get the dedicated port.
if [ ! -f "$PORT_FILE" ]; then
    if [ "$FRESH_INSTALL" -eq 1 ]; then
        printf '8023\n' > "$PORT_FILE"
    else
        printf '8020\n' > "$PORT_FILE"
    fi
fi
CHATTERBOX_PORT="${CHATTERBOX_PORT:-$(tr -d '[:space:]' < "$PORT_FILE")}"
case "$CHATTERBOX_PORT" in
    ''|*[!0-9]*) CHATTERBOX_PORT=8020 ;;
esac
export CHATTERBOX_PORT

echo ""
echo "Chatterbox will use port $CHATTERBOX_PORT."
echo "XTTS remains on port 8020."
echo ""

# chatterbox-tts pins numpy<1.26, which has no Python 3.13 wheels; Debian 13's python3 is 3.13.
if [ ! -x /usr/local/bin/ddistro_python311 ]; then
    echo "Update DwemerDistro, then install Chatterbox again."
    exit 1
fi
PYTHON311="$(/usr/local/bin/ddistro_python311)"
if [ -e "$VENV_DIR/bin/python" ] &&
   [ "$("$VENV_DIR/bin/python" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)" != "3.11" ]; then
    echo "Rebuilding the Chatterbox environment with Python 3.11."
    rm -rf "$VENV_DIR"
fi

# Create virtual environment if it doesn't exist
if [ ! -d "$VENV_DIR" ]; then
    echo "Creating Python virtual environment..."
    "$PYTHON311" -m venv venv
else
    echo "Virtual environment already exists."
fi

# Activate virtual environment
source venv/bin/activate

# Use DwemerDistro's validated CUDA selection; otherwise keep this environment CPU-only.
pytorch_gpu_available() {
    local cuda_home capability

    [ -r /var/lib/dwemerdistro/cuda-selection.env ] || return 1
    grep -qx 'CUDA_PYTORCH_SUPPORTED=1' /var/lib/dwemerdistro/cuda-selection.env || return 1
    # chatterbox-tts pins torch 2.6, which has no kernels for RTX 50-series (compute capability 10+) GPUs.
    capability="$(sed -n 's/^CUDA_COMPUTE_CAPABILITY=//p' /var/lib/dwemerdistro/cuda-selection.env | head -n 1)"
    [ "${capability%%.*}" -lt 10 ] 2>/dev/null || return 1
    cuda_home="$(sed -n 's#^CUDA_HOME=\(/usr/local/cuda-\(12\.8\|13\.0\|13\.1\)\)$#\1#p' /var/lib/dwemerdistro/cuda-selection.env | head -n 1)"
    [ -n "$cuda_home" ] && [ -x "$cuda_home/bin/nvcc" ]
}

# Upgrade pip and install dependencies
echo "Installing dependencies..."
python -m pip install --no-cache-dir --upgrade pip 'setuptools<81' wheel
if pytorch_gpu_available; then
    python -m pip install --no-cache-dir torch==2.6.0 torchaudio==2.6.0 --index-url https://download.pytorch.org/whl/cu126
else
    python -m pip install --no-cache-dir torch==2.6.0 torchaudio==2.6.0 --index-url https://download.pytorch.org/whl/cpu
fi
python -m pip install --no-cache-dir -e .
python -m pip install --no-cache-dir uvicorn fastapi

# Hugging Face login
echo
echo "=== Hugging Face Authentication ==="
echo "Enter your Hugging Face token below."
echo "This is required to download certain models."
echo

if hf auth whoami >/dev/null 2>&1; then
    echo "Hugging Face is already authenticated on this machine."
else
    while true; do
        read -r -p "Hugging Face token (type 'skip' to continue without logging in): " HF_TOKEN_INPUT

        if [ "$HF_TOKEN_INPUT" = "skip" ]; then
            echo "Skipping Hugging Face login. Model downloads may fail until you log in."
            break
        fi

        if [ -z "$HF_TOKEN_INPUT" ]; then
            echo "No token entered. Please paste a token or type 'skip'."
            continue
        fi

        python3 -c "from huggingface_hub import login; import sys; login(token=sys.stdin.readline().strip(), add_to_git_credential=False)" <<< "$HF_TOKEN_INPUT"
        unset HF_TOKEN_INPUT
        break
    done
fi

# User notice before launching service
echo
echo "This will start CHIM Chatterbox to download the selected model"
echo "Wait for the message:"
echo "  'Uvicorn running on http://0.0.0.0:$CHATTERBOX_PORT (Press CTRL+C to quit)'"
echo "Then close this window."
echo
echo "Press ENTER to continue"
read

# Enable Chatterbox automatically after install (GPU / CUDA mode).
# This creates the start.sh marker used by DwemerDistro startup and
# "Configure Installed Components" status checks.
ln -sf "$REPO_DIR/start-gpu.sh" "$REPO_DIR/start.sh"
chmod +x "$REPO_DIR/start-gpu.sh" "$REPO_DIR/start.sh"
echo "Chatterbox service enabled (GPU / CUDA mode)."

# Launch the service
python3 restapi.py
