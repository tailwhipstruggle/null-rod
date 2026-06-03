#!/bin/bash
set -e

source "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"

VOLUME_NAME="opencode-vol"
TOOL_NAME="opencode"
IMAGE="debian:stable-slim"

echo "=== OpenCode Harness Setup ==="
echo ""

# ── 1. Volume ──
ensure_volume "$VOLUME_NAME"

# ── 2. Ephemeral container: install CLI + authenticate ──
echo ""
echo "Launching setup container..."
echo "  - OpenCode will be installed into the volume."
echo "  - You will be dropped into a shell to authenticate."
echo "  - Run 'opencode' and complete any setup."
echo "  - Type 'exit' when done."
echo ""

podman run --rm -it --network=host \
    -v "${VOLUME_NAME}:/vol" \
    "$IMAGE" \
    bash -c '
        set -e
        echo "Installing OpenCode..."
        mkdir -p /vol/bin /vol/.local/share/opencode

        if ! command -v curl &>/dev/null; then
            apt-get update -qq && apt-get install -y -qq curl
        fi

        # The opencode installer hardcodes INSTALL_DIR=$HOME/.opencode/bin
        # and provides no flag to override it. So we let it install to its
        # default location, then copy the binary to the volume.
        curl -fsSL https://opencode.ai/install | bash -s -- --no-modify-path

        if [ -f "$HOME/.opencode/bin/opencode" ]; then
            cp "$HOME/.opencode/bin/opencode" /vol/bin/opencode
            chmod +x /vol/bin/opencode
            echo ""
            echo "[OK] Binary copied to volume at /vol/bin/opencode"
        else
            echo ""
            echo "[ERROR] Binary not found at $HOME/.opencode/bin/opencode"
            echo "        Searching for it..."
            find / -name "opencode" -type f 2>/dev/null || true
            echo ""
            echo "Installation may have failed. Check the output above."
            exit 1
        fi

        export PATH="/vol/bin:$PATH"
        export XDG_DATA_HOME="/vol/.local/share"

        echo ""
        echo "============================================"
        echo "  Installation complete."
        echo "  Run: opencode"
        echo "  Complete any setup, then type: exit"
        echo "============================================"
        echo ""
        bash

        echo ""
        echo "Ensuring volume permissions are set correctly for other users..."
        chmod -R 777 /vol/.local || true
    '

# ── 3. Host terminal + credential linking ──
echo ""
read -p "Would you like to enable using '${TOOL_NAME}' directly in your host terminal? (y/N) " -n 1 -r
echo ""
ENABLE_HOST_TERMINAL=false
if [[ $REPLY =~ ^[Yy]$ ]]; then
    ENABLE_HOST_TERMINAL=true
    MOUNTPOINT="$(podman volume inspect "$VOLUME_NAME" --format '{{.Mountpoint}}')"

    # Symlink credentials on host (opencode stores config in .local/share/opencode)
    echo "Linking credentials to $HOME/.local/share/opencode..."
    mkdir -p "$HOME/.local/share"
    ln -sfn "$MOUNTPOINT/.local/share/opencode" "$HOME/.local/share/opencode"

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

# Tool-specific host symlink functions for opencode
host_link_skills() {
    mkdir -p "$HOME/.config/opencode"
    ln -sfn "$1" "$HOME/.config/opencode/skills"
    echo "[OK] Linked skills directory on host to ~/.config/opencode/skills"
}

host_link_agents() {
    mkdir -p "$HOME/.config/opencode"
    ln -sfn "$1" "$HOME/.config/opencode/agents"
    echo "[OK] Linked agents directory on host to ~/.config/opencode/agents"
}

host_link_prompts() {
    mkdir -p "$HOME/.config/opencode"
    ln -sfn "$1" "$HOME/.config/opencode/prompts"
    echo "[OK] Linked prompts directory on host to ~/.config/opencode/prompts"
}

echo ""
configure_custom_dirs "$TOOL_NAME"

# ── 5. Done ──
echo ""
echo "[OK] OpenCode harness provisioned."
echo "     Volume: $VOLUME_NAME"
echo ""
echo "To attach to a DevContainer, add this mount to your devcontainer.json:"
echo "  \"source=${VOLUME_NAME},target=/tool/opencode,type=volume\""
