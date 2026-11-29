#!/bin/bash
# lib.sh — Shared functions for null-rod tool setup scripts
#
# Source this in a tool's setup.sh:
#   source "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"
#
# Then call functions in order.  Each tool's setup.sh is responsible for:
#   1. Defining VOLUME_NAME, TOOL_NAME, IMAGE
#   2. Running its own ephemeral container install
#   3. Linking its own credential/knowledge symlinks on the host

# ── Volume ──

ensure_volume() {
    local vol_name="${1:?}"
    if podman volume exists "$vol_name" 2>/dev/null; then
        echo "[OK] Volume '$vol_name' already exists."
    else
        podman volume create "$vol_name"
        echo "[OK] Created volume '$vol_name'."
    fi
}

# ── Shell RC Detection ──
# Sets globals: SHELL_RC, IS_FISH
# Returns 0 if a writable RC file was found, 1 otherwise.

detect_shell_rc() {
    SHELL_RC=""
    IS_FISH=false

    if [ -n "$SHELL" ]; then
        local shell_name
        shell_name="$(basename "$SHELL")"
        if [ "$shell_name" = "zsh" ] && [ -f "$HOME/.zshrc" ]; then
            SHELL_RC="$HOME/.zshrc"
        elif [ "$shell_name" = "fish" ]; then
            SHELL_RC="$HOME/.config/fish/config.fish"
            IS_FISH=true
        elif [ -f "$HOME/.bashrc" ]; then
            SHELL_RC="$HOME/.bashrc"
        fi
    fi

    if [ -z "$SHELL_RC" ]; then
        if [ -d "$HOME/.config/fish" ] || command -v fish &>/dev/null; then
            SHELL_RC="$HOME/.config/fish/config.fish"
            IS_FISH=true
        elif [ -f "$HOME/.bashrc" ]; then
            SHELL_RC="$HOME/.bashrc"
        fi
    fi

    [ -n "$SHELL_RC" ]
}

# ── Idempotent PATH Injection ──

inject_path_block() {
    local shell_rc="${1:?}"
    local tool_name="${2:?}"
    local mountpoint="${3:?}"
    local is_fish="${4:-false}"

    local marker_start="# >>> null-rod: ${tool_name} <<<"
    local marker_end="# <<< null-rod: ${tool_name} <<<"

    mkdir -p "$(dirname "$shell_rc")"
    touch "$shell_rc"

    # Remove any existing block for this tool
    local tmp
    tmp="$(mktemp)"
    awk -v start="$marker_start" -v end="$marker_end" '
        $0 == start { skip=1; next }
        $0 == end   { skip=0; next }
        !skip
    ' "$shell_rc" > "$tmp"
    mv "$tmp" "$shell_rc"

    # Append new block
    if [ "$is_fish" = true ]; then
        printf '%s\nfish_add_path "%s"\n%s\n' \
            "$marker_start" "$mountpoint/bin" "$marker_end" >> "$shell_rc"
    else
        printf '%s\nexport PATH="%s/bin:$PATH"\n%s\n' \
            "$marker_start" "$mountpoint" "$marker_end" >> "$shell_rc"
    fi
}

# ── Symlink Helper ──

link_path() {
    local source="$1"
    local destination="$2"

    if [[ -e "$destination" && ! -L "$destination" ]]; then
        printf '[WARN] Keeping existing path: %s\n' "$destination" >&2
        return 0
    fi

    ln -sfnT -- "$source" "$destination"
}

# ── Config File Helper ──

write_config_entry() {
    local key="${1:?}"
    local val="${2:?}"
    local file="${3:?}"

    mkdir -p "$(dirname "$file")"
    touch "$file"

    local tmp
    tmp="$(mktemp)"
    grep -v "^export ${key}=" "$file" > "$tmp" || true
    printf 'export %s=%q\n' "$key" "$val" >> "$tmp"
    mv "$tmp" "$file"
}

# ── Custom Directory Configuration ──
#
# Interactive prompt that collects shared/skills/agents/prompts directories.
# Call from a tool's setup.sh after host terminal setup.
#
# Arguments:
#   $1 — tool name (used for host symlink prompt message)
#
# Before calling, the caller SHOULD define these shell functions to handle
# the host-side symlinking (each receives the host path as $1):
#
#   host_link_skills()    — symlink skills on host
#   host_link_agents()    — symlink agents on host
#   host_link_prompts()   — symlink prompts on host
#
# If a function is not defined, the corresponding step is skipped.
#
# The caller MUST also set these globals before calling:
#   ENABLE_HOST_TERMINAL  — true/false (controls whether host symlinks happen)
#   CONFIG_FILE           — path to the config.env file
#
# After calling, these globals are set:
#   HOST_SKILLS, HOST_AGENTS, HOST_PROMPTS
#
# Returns 0.

configure_custom_dirs() {
    local tool_name="${1:?}"

    HOST_SKILLS=""
    HOST_AGENTS=""
    HOST_PROMPTS=""

    local prompt_extra=""
    # Detect if the caller defined host_link_prompts (supports prompts)
    if declare -F host_link_prompts &>/dev/null; then
        prompt_extra=", or prompts"
    else
        prompt_extra=""
    fi

    read -p "Would you like to configure custom/shared directories for skills, agents${prompt_extra}? (y/N) " -n 1 -r
    echo ""
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        return 0
    fi

    # ── Shared directory ──
    local shared_prompt="Enter host path to shared directory (containing skills/agents"
    if declare -F host_link_prompts &>/dev/null; then
        shared_prompt="${shared_prompt}/prompts"
    fi
    shared_prompt="${shared_prompt}, leave empty to configure individually): "

    IFS= read -r -p "$shared_prompt" input_shared

    if [ -n "$input_shared" ]; then
        local host_shared="${input_shared/#\~/$HOME}"
        IFS= read -r -p "Enter container path to this shared directory (e.g. /workspace/shared, leave empty if same): " input_shared_container
        local container_shared="${input_shared_container:-$host_shared}"

        write_config_entry "NULL_ROD_SHARED_DIR_HOST" "$host_shared" "$CONFIG_FILE"
        write_config_entry "NULL_ROD_SHARED_DIR_CONTAINER" "$container_shared" "$CONFIG_FILE"

        [ -d "$host_shared/skills" ] && HOST_SKILLS="$host_shared/skills"
        [ -d "$host_shared/agents" ] && HOST_AGENTS="$host_shared/agents"
        if declare -F host_link_prompts &>/dev/null; then
            [ -d "$host_shared/prompts" ] && HOST_PROMPTS="$host_shared/prompts"
        fi
    else
        # ── Skills ──
        IFS= read -r -p "Enter host path to skills directory (leave empty to skip): " input_skills
        if [ -n "$input_skills" ]; then
            HOST_SKILLS="${input_skills/#\~/$HOME}"
            IFS= read -r -p "Enter container path to skills directory (leave empty if same): " input_skills_container
            local container_skills="${input_skills_container:-$HOST_SKILLS}"
            write_config_entry "NULL_ROD_SKILLS_DIR_HOST" "$HOST_SKILLS" "$CONFIG_FILE"
            write_config_entry "NULL_ROD_SKILLS_DIR_CONTAINER" "$container_skills" "$CONFIG_FILE"
        fi

        # ── Agents ──
        IFS= read -r -p "Enter host path to agents directory (leave empty to skip): " input_agents
        if [ -n "$input_agents" ]; then
            HOST_AGENTS="${input_agents/#\~/$HOME}"
            IFS= read -r -p "Enter container path to agents directory (leave empty if same): " input_agents_container
            local container_agents="${input_agents_container:-$HOST_AGENTS}"
            write_config_entry "NULL_ROD_AGENTS_DIR_HOST" "$HOST_AGENTS" "$CONFIG_FILE"
            write_config_entry "NULL_ROD_AGENTS_DIR_CONTAINER" "$container_agents" "$CONFIG_FILE"
        fi

        # ── Prompts (only if tool supports them) ──
        if declare -F host_link_prompts &>/dev/null; then
            IFS= read -r -p "Enter host path to prompts directory (leave empty to skip): " input_prompts
            if [ -n "$input_prompts" ]; then
                HOST_PROMPTS="${input_prompts/#\~/$HOME}"
                IFS= read -r -p "Enter container path to prompts directory (leave empty if same): " input_prompts_container
                local container_prompts="${input_prompts_container:-$HOST_PROMPTS}"
                write_config_entry "NULL_ROD_PROMPTS_DIR_HOST" "$HOST_PROMPTS" "$CONFIG_FILE"
                write_config_entry "NULL_ROD_PROMPTS_DIR_CONTAINER" "$container_prompts" "$CONFIG_FILE"
            fi
        fi
    fi

    # ── Host symlinks (only if host terminal was enabled) ──
    if [ "${ENABLE_HOST_TERMINAL:-false}" = true ]; then
        if [ -n "$HOST_SKILLS" ] && [ -d "$HOST_SKILLS" ] && declare -F host_link_skills &>/dev/null; then
            host_link_skills "$HOST_SKILLS"
        fi
        if [ -n "$HOST_AGENTS" ] && [ -d "$HOST_AGENTS" ] && declare -F host_link_agents &>/dev/null; then
            host_link_agents "$HOST_AGENTS"
        fi
        if [ -n "$HOST_PROMPTS" ] && [ -d "$HOST_PROMPTS" ] && declare -F host_link_prompts &>/dev/null; then
            host_link_prompts "$HOST_PROMPTS"
        fi
    fi
}
