# Antigravity Harness

This directory manages the [Antigravity](https://antigravity.google) (`agy`) CLI agent.

## Setup (One-Time)

Run the setup script to create the `antigravity-vol` named volume, install the CLI, and authenticate:

```bash
bash setup.sh
```

This will:
1. Create a Podman named volume called `antigravity-vol`.
2. Launch an ephemeral container that downloads the `agy` binary into the volume.
3. Drop you into a shell where you run `agy` and complete the login flow.
4. Your authentication state is saved into the volume and persists when dev containers are rebuilt.

## Attaching to a Project

Add the following mount to any project's `devcontainer.json`:

```json
"mounts": [
    "source=antigravity-vol,target=/tool/antigravity,type=volume"
]
```

The project's `postCreateCommand` should run `null-rod/scripts/setup-env.sh`, which will automatically detect the mounted tool and add it to your PATH.

## What's in the Volume

```
antigravity-vol/
├── bin/
│   └── agy          # The CLI binary
└── .gemini/         # Authentication state (tokens, session)
```
