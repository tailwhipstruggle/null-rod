#!/bin/bash
set -e

source "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"

VOLUME_NAME="antigravity-vol"
TOOL_NAME="antigravity"
IMAGE="debian:stable-slim"

echo "=== Antigravity Harness Setup ==="
echo ""

# ── 1. Volume ──
ensure_volume "$VOLUME_NAME"

# ── 2. Ephemeral container: install CLI + authenticate ──
echo ""
echo "Launching setup container..."
echo "  - The agy CLI will be installed into the volume."
echo "  - You will be dropped into a shell to authenticate."
echo "  - Run 'agy' and complete the login flow."
echo "  - Type 'exit' when done."
echo ""

podman run --rm -it --network=host \
    -v "${VOLUME_NAME}:/vol" \
    "$IMAGE" \
    bash -c '
        set -e
        echo "Installing Antigravity CLI into /vol/bin..."
        mkdir -p /vol/bin /vol/.gemini

        if command -v curl &>/dev/null; then
            curl -fsSL https://antigravity.google/cli/install.sh | bash -s -- --dir /vol/bin
        else
            apt-get update -qq && apt-get install -y -qq curl
            curl -fsSL https://antigravity.google/cli/install.sh | bash -s -- --dir /vol/bin
        fi

        export PATH="/vol/bin:$PATH"
        ln -sfn /vol/.gemini "$HOME/.gemini"

        echo ""
        echo "============================================"
        echo "  Installation complete."
        echo "  Run: agy"
        echo "  Complete the login flow, then type: exit"
        echo "============================================"
        echo ""
        bash

        echo ""
        echo "Ensuring volume permissions are set correctly for other users..."
        chmod -R 777 /vol/.gemini || true
    '

# ── 3. Host terminal + credential linking ──
echo ""
read -p "Would you like to enable using '${TOOL_NAME}' directly in your host terminal? (y/N) " -n 1 -r
echo ""
ENABLE_HOST_TERMINAL=false
if [[ $REPLY =~ ^[Yy]$ ]]; then
    ENABLE_HOST_TERMINAL=true
    MOUNTPOINT="$(podman volume inspect "$VOLUME_NAME" --format '{{.Mountpoint}}')"

    # Symlink credentials on host (antigravity stores auth in .gemini)
    echo "Linking credentials inside $HOME/.gemini..."
    mkdir -p "$HOME/.gemini"
    if [ -d "$MOUNTPOINT/.gemini" ]; then
        for item in "$MOUNTPOINT"/.gemini/* "$MOUNTPOINT"/.gemini/.*; do
            base="$(basename "$item")"
            if [ "$base" != "." ] && [ "$base" != ".." ]; then
                ln -sfn "$item" "$HOME/.gemini/$base"
            fi
        done
    fi

    # Inject PATH into shell RC
    if detect_shell_rc; then
        inject_path_block "$SHELL_RC" "$TOOL_NAME" "$MOUNTPOINT" "$IS_FISH"
        echo "[OK] Added ${TOOL_NAME} path to $SHELL_RC. Run 'source $SHELL_RC' to apply."
    else
        echo "[WARN] Could not find ~/.bashrc, ~/.zshrc or ~/.config/fish/config.fish to update PATH."
        echo "You can manually add this to your PATH:"
        echo "  export PATH=\"$MOUNTPOINT/bin:\$PATH\""
    fi
fi

# ── 4. Custom directories ──
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_FILE="$REPO_ROOT/.antigravitycli/config.env"

# Tool-specific host symlink functions for antigravity
host_link_skills() {
    mkdir -p "$HOME/.gemini/antigravity" "$HOME/.gemini/antigravity-cli"
    ln -sfn "$1" "$HOME/.gemini/skills"
    ln -sfn "$1" "$HOME/.gemini/antigravity/skills"
    ln -sfn "$1" "$HOME/.gemini/antigravity-cli/skills"
    echo "[OK] Linked skills directory on host to ~/.gemini/skills"
}

host_link_agents() {
    mkdir -p "$HOME/.gemini/antigravity" "$HOME/.gemini/antigravity-cli"
    ln -sfn "$1" "$HOME/.gemini/agents"
    ln -sfn "$1" "$HOME/.gemini/antigravity/agents"
    ln -sfn "$1" "$HOME/.gemini/antigravity-cli/agents"
    echo "[OK] Linked agents directory on host to ~/.gemini/agents"
}

echo ""
configure_custom_dirs "$TOOL_NAME"

# ── 5. Done ──
echo ""
echo "[OK] Antigravity harness provisioned."
echo "     Volume: $VOLUME_NAME"
echo ""
echo "To attach to a DevContainer, add this mount to your devcontainer.json:"
echo "  \"source=${VOLUME_NAME},target=/tool/antigravity,type=volume\""
