# null-rod

It *does* nothing.

## Problem Statement

Learning to use different AI harnesses can waste a lot of a dev's time. I've made several iterations of a toolset similar to this myself, and searching on GitHub reveals tons of similar projects. I wanted a way to collect skills in one place, put AI harnesses in containers, and to ensure they plug in seamlessly to the containers I already work with. The "best harness" TUI/CLI and "best value" subscription (and "best" plugins) seems to change every couple of weeks, and if I want to spend less time iterating on tools to translate my AI knowledge from one place to another and more time actually experimenting with them, the better solution is to *do* nothing.

## Quick Start (Fresh Machine)

### Prerequisites
- [Podman](https://podman.io/)
- IDE w/ DevContainers support
- Git

### 1. Clone this repo

```bash
git clone https://github.com/YOUR_USER/null-rod.git ~/Documents/Projects/null-rod
cd ~/Documents/Projects/null-rod
```

### 2. Authenticate with your AI tools

Each tool has its own setup script that creates a dedicated Podman volume, installs the binary, and prompts you to log in.

```bash
# Set up Antigravity
bash antigravity/setup.sh

# Set up OpenCode
bash opencode/setup.sh
```

After this, the volumes (`antigravity-vol`, `opencode-vol`) store your config, with symlinks to the repo's skills and agents.

### 3. Attach to any project

Clone any project, then add the tool volumes to its `devcontainer.json`:

```json
{
  "name": "My Project",
  "image": "mcr.microsoft.com/devcontainers/base:ubuntu",
  "mounts": [
    "source=antigravity-vol,target=/tool/antigravity,type=volume",
    "source=opencode-vol,target=/tool/opencode,type=volume",
    "source=${localEnv:HOME}/Documents/Projects/null-rod,target=/workspace/.ai-config,type=bind,consistency=cached"
  ],
  "runArgs": [
    "--userns=keep-id"
  ],
  "containerEnv": {
    "PATH": "/tool/antigravity/bin:/tool/opencode/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
    "PROMPT_COMMAND": "if [ ! -f ~/.gemini/antigravity-cli/antigravity-oauth-token ] || [ ! -d ~/.local/share/opencode ]; then bash /workspace/.ai-config/scripts/setup-env.sh >/dev/null 2>&1; fi"
  },
  "postCreateCommand": "bash /workspace/.ai-config/scripts/setup-env.sh"
}
```

Open the project in a DevContainer. The `runArgs` maps user IDs correctly under rootless Podman to prevent permission errors, and the `containerEnv` block bakes the tool binaries directly on PATH.

See [devcontainer-template.json](devcontainer-template.json) for a copy-paste reference.

---

### How It Works

**Binaries** are on PATH via `containerEnv` — this is applied directly at the container level by the engine, ensuring tools work instantly in all terminals.

**Credentials** are copied into the container by `setup-env.sh` when `postCreateCommand` fires. If that hook doesn't fire, you can run it manually once:
```bash
bash /workspace/.ai-config/scripts/setup-env.sh
```

**Self-managed skills/agents/prompts** can be linked into each tool's global search path inside the DevContainer, by specifying custom paths using environment variables or command-line flags.

---

## IDE Integration & Troubleshooting

### Silencing the Podman Emulation Notice
Podman's Docker emulation prints to `stderr`, which the IDE treats as a fatal crash. Silence it:
```bash
mkdir -p ~/.config/containers && touch ~/.config/containers/nodocker
```

### How to force-rebuild when the menu action is missing
If the IDE's Command Palette does not expose a "Rebuild Container" command, delete the container on your host:
```bash
# Find and remove the active container
podman ps -a
podman rm -f <container_name_or_id>

# Reopen the project folder in the IDE — it will rebuild from scratch.
```

### Named Volume Persistence
Your tool binaries and credentials live in persistent named volumes on the host. **Deleting, rebuilding, or creating new development containers (DevContainers) will NEVER destroy your tools or force you to re-authenticate**, as the volumes persist independently on the host and are simply remounted. (Note: Explicitly deleting the Podman named volumes themselves on the host will delete your tools and credentials, requiring you to run `setup.sh` again.)


### Accessing volumes directly on your host
Podman stores rootless volumes as ordinary directories:
```
~/.local/share/containers/storage/volumes/antigravity-vol/_data/
~/.local/share/containers/storage/volumes/opencode-vol/_data/
```
You can browse, backup, or inspect these at any time.

---

## Self-Managed Skills, Agents & Prompts

To keep things clean, managing your own skills, agents, and prompts is completely separate from `null-rod` (it does not package or version control them for you). Instead, `null-rod` provides clean hooks to link your existing folders into the containers.

### How to link your folders

You can specify where your skills, agents, and prompts live using environment variables or command-line flags when running `setup-env.sh`.

#### 1. Via Environment Variables (Recommended)
Add any of these to your `devcontainer.json` under `containerEnv` (or mount the directory into your container first if it is outside your workspace):

```json
  "containerEnv": {
    "NULL_ROD_SHARED_DIR": "/workspace/my-shared-ai",
    "NULL_ROD_SKILLS_DIR": "/workspace/my-skills",
    "NULL_ROD_AGENTS_DIR": "/workspace/my-agents",
    "NULL_ROD_PROMPTS_DIR": "/workspace/my-prompts"
  }
```

- `NULL_ROD_SHARED_DIR`: A single folder containing `skills/`, `agents/`, and/or `prompts/` subdirectories. `null-rod` will automatically detect and link those subfolders.
- `NULL_ROD_SKILLS_DIR` / `NULL_ROD_AGENTS_DIR` / `NULL_ROD_PROMPTS_DIR`: Point to individual directories directly.

#### 2. Via Command Line Flags
You can also pass them as arguments to `setup-env.sh` in your `postCreateCommand`:

```bash
bash /workspace/.ai-config/scripts/setup-env.sh --shared-dir /workspace/my-shared-ai
```

Available flags:
- `-s`, --shared-dir <path>
- `--skills-dir <path>`
- `--agents-dir <path>`
- `--prompts-dir <path>`

---

## Repo Structure

```
null-rod/
├── antigravity/                 # Antigravity (agy) — shell agent
│   ├── setup.sh                 #   Provisions antigravity-vol (one-time)
│   └── README.md
│
├── opencode/                    # OpenCode — shell agent
│   ├── setup.sh                 #   Provisions opencode-vol (one-time)
│   └── README.md
│
├── scripts/
│   ├── lib.sh                   #   Shared functions for tool setup scripts
│   └── setup-env.sh             #   Idempotent DevContainer injection script
│
├── devcontainer-template.json   # Reference devcontainer.json for any project
└── README.md
```

## Architecture

### CLI Agents (Antigravity, OpenCode)
**Shell agents** — they run commands, read/write files, and use the project's toolchain. They execute *inside* the project's DevContainer. Their binaries and auth state live in dedicated named volumes that get mounted into the container. PATH is set via `containerEnv` (no lifecycle hooks needed).

### Shared Knowledge
Your self-managed skills, agent personas, and prompt templates can be bind-mounted into every container and symlinked into each tool's global search path via environment variables or command-line flags.

## Adding a New Tool

Each tool gets its own subdirectory with a `setup.sh`, a `README.md`, and whatever else it needs. The `setup.sh` calls shared functions from [`scripts/lib.sh`](scripts/lib.sh) to handle volume creation, shell RC injection, and custom directory configuration — so adding a tool is mostly defining constants and writing the install logic.

### Checklist

1. **Create the directory** — e.g. `mkdir claude-code && cd claude-code`

2. **Write `setup.sh`** — use this skeleton (see the [antigravity](antigravity/setup.sh) and [opencode](opencode/setup.sh) scripts for reference):

   ```bash
   #!/bin/bash
   set -e
   source "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"

   VOLUME_NAME="<tool>-vol"
   TOOL_NAME="<tool>"
   IMAGE="debian:stable-slim"

   echo "=== <Tool> Harness Setup ==="
   echo ""

   # 1. Create the named volume (idempotent)
   ensure_volume "$VOLUME_NAME"

   # 2. Run an ephemeral container to install the CLI and collect auth
   podman run --rm -it --network=host \
       -v "${VOLUME_NAME}:/vol" \
       "$IMAGE" \
       bash -c '
           # Install the tool binary into /vol/bin
           # Symlink/write auth state into the volume
           # Drop the user into a shell for login, then exit
           bash
       '

   # 3. Host terminal integration
   #    - Symlink credentials from the volume mountpoint into $HOME
   #    - Inject /vol/bin into the user's shell RC via detect_shell_rc /
   #      inject_path_block (both from lib.sh)

   # 4. Custom skill/agent/prompt directories (optional)
   #    - Define host_link_skills / host_link_agents / host_link_prompts
   #      functions for tool-specific symlink paths, then call:
   #    configure_custom_dirs "$TOOL_NAME"

   echo "[OK] <Tool> harness provisioned."
   ```

3. **Add a `README.md`** — document the volume contents and mount path (see the existing ones for the format).

4. **Add the volume mount** to `devcontainer-template.json`:
   ```json
   "source=<tool>-vol,target=/tool/<tool>,type=volume"
   ```

5. **Add the `/tool/<tool>/bin` path** to `containerEnv.PATH` in `devcontainer-template.json`.

6. **Update `setup-env.sh`** if the tool stores credentials in a non-standard location (see the `.gemini` and `.local/share/opencode` credential handling blocks around lines 96–108).

### Shared Library Reference

`scripts/lib.sh` provides these functions:

| Function | Purpose |
|----------|---------|
| `ensure_volume <name>` | Creates a Podman named volume (idempotent) |
| `detect_shell_rc` | Detects the user's shell RC file; sets `SHELL_RC` and `IS_FISH` globals |
| `inject_path_block <rc> <tool> <mountpoint> <is_fish>` | Idempotent marker-based PATH injection into shell config |
| `write_config_entry <key> <value> <file>` | Writes/updates an `export` line in a config file |
| `configure_custom_dirs <tool>` | Interactive prompt flow for shared / skills / agents / prompts directories |

`configure_custom_dirs` expects the caller to define shell functions for host-side symlinking (`host_link_skills`, `host_link_agents`, `host_link_prompts`). If a function is defined the prompt will mention the corresponding directory type; if not it will be skipped.

---

## Disclaimer & Trademarks

This project, `null-rod`, is an independent open-source utility designed to facilitate local development environments. It is not affiliated with, sponsored by, or endorsed by Google, the OpenCode team, Podman, or any other trademark owners or creators of the external programs referenced herein. 

All trademarks, service marks, product names, and company names mentioned in this project are the property of their respective owners. Their mention in this repository is solely for informational and compatibility purposes under nominative fair use.

