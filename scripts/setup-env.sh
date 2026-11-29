#!/bin/bash
# setup-env.sh — Idempotent DevContainer injection script for null-rod
#
# This script is run as a postCreateCommand inside any DevContainer.
# It detects mounted tool volumes at /tool/*, injects their binaries
# into the PATH, links credential directories, and links shared
# knowledge from the null-rod config mount.
#
# Safe to run multiple times — uses managed blocks in .bashrc.

set -e

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

MARKER_START="# >>> null-rod <<<"
MARKER_END="# <<< null-rod <<<"
BASHRC="$HOME/.bashrc"
AI_CONFIG="/workspace/.ai-config"
TOOL_ROOT="/tool"

echo "=== null-rod DevContainer Injection ==="

# ─── 0. Parse custom paths (CLI options, config file, or env vars) ───
SHARED_DIR="${NULL_ROD_SHARED_DIR:-}"
SKILLS_DIR="${NULL_ROD_SKILLS_DIR:-}"
AGENTS_DIR="${NULL_ROD_AGENTS_DIR:-}"
PROMPTS_DIR="${NULL_ROD_PROMPTS_DIR:-}"

# Load custom config if present
CONFIG_FILE="$AI_CONFIG/.antigravitycli/config.env"
if [ -f "$CONFIG_FILE" ]; then
    source "$CONFIG_FILE"
    SHARED_DIR="${NULL_ROD_SHARED_DIR_CONTAINER:-$SHARED_DIR}"
    SKILLS_DIR="${NULL_ROD_SKILLS_DIR_CONTAINER:-$SKILLS_DIR}"
    AGENTS_DIR="${NULL_ROD_AGENTS_DIR_CONTAINER:-$AGENTS_DIR}"
    PROMPTS_DIR="${NULL_ROD_PROMPTS_DIR_CONTAINER:-$PROMPTS_DIR}"
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        -s|--shared-dir|--skills-dir|--agents-dir|--prompts-dir)
            if [[ $# -lt 2 || -z "$2" || "$2" == --* ]]; then
                printf '[ERROR] %s requires a directory path.\n' "$1" >&2
                exit 1
            fi
            ;;
    esac
    case "$1" in
        -s|--shared-dir)
            SHARED_DIR="$2"
            shift 2
            ;;
        --skills-dir)
            SKILLS_DIR="$2"
            shift 2
            ;;
        --agents-dir)
            AGENTS_DIR="$2"
            shift 2
            ;;
        --prompts-dir)
            PROMPTS_DIR="$2"
            shift 2
            ;;
        *)
            echo "[ERROR] Unknown option: $1"
            echo "Usage: $0 [options]"
            echo "Options:"
            echo "  -s, --shared-dir <path>  Path to shared directory"
            echo "  --skills-dir <path>      Path to custom skills directory"
            echo "  --agents-dir <path>      Path to custom agents directory"
            echo "  --prompts-dir <path>     Path to custom prompts directory"
            exit 1
            ;;
    esac
done

# If shared-dir is provided, default sub-directories if they aren't explicitly configured
if [ -n "$SHARED_DIR" ]; then
    if [ -z "$SKILLS_DIR" ] && [ -d "$SHARED_DIR/skills" ]; then
        SKILLS_DIR="$SHARED_DIR/skills"
    fi
    if [ -z "$AGENTS_DIR" ] && [ -d "$SHARED_DIR/agents" ]; then
        AGENTS_DIR="$SHARED_DIR/agents"
    fi
    if [ -z "$PROMPTS_DIR" ] && [ -d "$SHARED_DIR/prompts" ]; then
        PROMPTS_DIR="$SHARED_DIR/prompts"
    fi
fi

# ─── 1. Auto-detect mounted tool volumes ────────────────────────────
path_entries=()

if [ -d "$TOOL_ROOT" ]; then
    for tool_dir in "$TOOL_ROOT"/*/; do
        [ -d "$tool_dir" ] || continue
        tool_name="$(basename "$tool_dir")"

        # Add bin/ to PATH if it exists
        if [ -d "${tool_dir}bin" ]; then
            path_entries+=("${tool_dir}bin")
            echo "[OK] Detected tool: $tool_name (${tool_dir}bin)"
        fi

        # ── Credential handling: Symlink to persistent volume mounts ──
        # Antigravity: .gemini directory
        if [ -d "${tool_dir}.gemini" ]; then
            link_path "${tool_dir}.gemini" "$HOME/.gemini"
        fi

        # OpenCode: .local/share/opencode directory
        if [ -d "${tool_dir}.local/share/opencode" ]; then
            mkdir -p "$HOME/.local/share"
            link_path "${tool_dir}.local/share/opencode" "$HOME/.local/share/opencode"
        fi
    done
else
    echo "[WARN] No tool volumes mounted at $TOOL_ROOT"
fi

# ─── 2. Link shared knowledge ───────────────────────────────────────
# Link shared directory if configured and exists
if [ -n "$SHARED_DIR" ] && [ -d "$SHARED_DIR" ]; then
    mkdir -p "$HOME/.ai"
    link_path "$SHARED_DIR" "$HOME/.ai/shared"
    echo "[OK] Linked shared knowledge directory to ~/.ai/shared"
fi

# Link skills if configured and exists
if [ -n "$SKILLS_DIR" ] && [ -d "$SKILLS_DIR" ]; then
    # Antigravity (agy) skills
    mkdir -p "$HOME/.gemini/antigravity" "$HOME/.gemini/antigravity-cli"
    link_path "$SKILLS_DIR" "$HOME/.gemini/skills"
    link_path "$SKILLS_DIR" "$HOME/.gemini/antigravity/skills"
    link_path "$SKILLS_DIR" "$HOME/.gemini/antigravity-cli/skills"

    # OpenCode skills
    mkdir -p "$HOME/.config/opencode"
    link_path "$SKILLS_DIR" "$HOME/.config/opencode/skills"
    echo "[OK] Linked custom skills from $SKILLS_DIR"
fi

# Link agents if configured and exists
if [ -n "$AGENTS_DIR" ] && [ -d "$AGENTS_DIR" ]; then
    # Antigravity (agy) agents
    mkdir -p "$HOME/.gemini/antigravity" "$HOME/.gemini/antigravity-cli"
    link_path "$AGENTS_DIR" "$HOME/.gemini/agents"
    link_path "$AGENTS_DIR" "$HOME/.gemini/antigravity/agents"
    link_path "$AGENTS_DIR" "$HOME/.gemini/antigravity-cli/agents"

    # OpenCode agents
    mkdir -p "$HOME/.config/opencode"
    link_path "$AGENTS_DIR" "$HOME/.config/opencode/agents"
    echo "[OK] Linked custom agents from $AGENTS_DIR"
fi

# Link prompts if configured and exists
if [ -n "$PROMPTS_DIR" ] && [ -d "$PROMPTS_DIR" ]; then
    # OpenCode prompts
    mkdir -p "$HOME/.config/opencode"
    link_path "$PROMPTS_DIR" "$HOME/.config/opencode/prompts"
    echo "[OK] Linked custom prompts from $PROMPTS_DIR"
fi

# ─── 3. Set environment variables ───────────────────────────────────
env_lines=()

if [ -d "$AI_CONFIG/antigravity" ]; then
    env_lines+=("export ANTIGRAVITY_CONFIG_DIR=\"$AI_CONFIG/antigravity\"")
fi
if [ -d "$AI_CONFIG/opencode" ]; then
    env_lines+=("export OPENCODE_CONFIG_DIR=\"$AI_CONFIG/opencode\"")
fi

# ─── 4. Idempotent .bashrc injection ────────────────────────────────
# Build the managed block content
block_content="$MARKER_START"
for p in "${path_entries[@]}"; do
    block_content+="\nexport PATH=\"$p:\$PATH\""
done
for e in "${env_lines[@]}"; do
    block_content+="\n$e"
done
block_content+="\n$MARKER_END"

# Remove any existing managed block
if [ -f "$BASHRC" ]; then
    # Use a temp file to avoid sed -i portability issues
    tmp="$(mktemp)"
    awk -v start="$MARKER_START" -v end="$MARKER_END" '
        $0 == start { skip=1; next }
        $0 == end   { skip=0; next }
        !skip
    ' "$BASHRC" > "$tmp"
    mv "$tmp" "$BASHRC"
fi

# Append the new managed block
echo -e "$block_content" >> "$BASHRC"
echo "[OK] Updated .bashrc (managed block)"

echo ""
echo "=== Injection complete ==="
