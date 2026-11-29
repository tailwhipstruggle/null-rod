# OpenCode Harness

This directory manages the [OpenCode](https://opencode.ai) CLI agent.

## Setup (One-Time)

Run the setup script to create the `opencode-vol` named volume, install the CLI, and authenticate:

```bash
bash setup.sh
```

This will:
1. Create a Podman named volume called `opencode-vol`.
2. Launch an ephemeral container that downloads the OpenCode binary into the volume.
3. Drop you into a shell where you run `opencode` and complete any setup/auth.
4. Your state is saved into the volume and persists when dev containers are rebuilt.

## Attaching to a Project

Add the following mount to any project's `devcontainer.json`:

```json
"mounts": [
    "source=opencode-vol,target=/tool/opencode,type=volume"
]
```

The project's `postCreateCommand` should run `null-rod/scripts/setup-env.sh`, which will automatically detect the mounted tool and add it to your PATH.

## What's in the Volume

```
opencode-vol/
├── bin/
│   └── opencode                # The CLI binary
└── .local/share/opencode/      # Auth state (API keys, tokens)
```
