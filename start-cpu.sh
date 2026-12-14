#!/bin/bash

BASE_DIR="/home/dwemer"
REPO_URL="https://github.com/Dwemer-Dynamics/chatterbox"
REPO_DIR="$BASE_DIR/chatterbox"
VENV_DIR="$REPO_DIR/venv"

cd "$REPO_DIR"

# Only the installer can build a working venv; an empty one made here could never start the server.
if [ ! -x "$VENV_DIR/bin/python" ]; then
    echo "Chatterbox is not installed (no venv). Install it again from the DwemerDistro launcher."
    exit 1
fi

# Activate virtual environment
source venv/bin/activate

export CHATTERBOX_HOST="${CHATTERBOX_HOST:-0.0.0.0}"
if [ -z "${CHATTERBOX_PORT:-}" ] && [ -f "$REPO_DIR/.dwemerdistro-port" ]; then
    CHATTERBOX_PORT="$(tr -d '[:space:]' < "$REPO_DIR/.dwemerdistro-port")"
fi
case "${CHATTERBOX_PORT:-}" in
    ''|*[!0-9]*) CHATTERBOX_PORT=8020 ;;
esac
export CHATTERBOX_PORT

# Launch the service
python3 restapi.py &> log.txt &
