# codemagic

Turns a Codemagic Apple Silicon build machine into a dev Mac for [bib](https://github.com/Bip-Hack/bib) (private), with opencode signed in to Google. The machine is wiped after every build, so setup is one command each time.

## Each new build

1. Start the `dev-mac` workflow in Codemagic with SSH access enabled. The build installs the toolchain itself (`bootstrap.sh`), then stays alive until the 120-minute limit.
2. On your own machine, paste the SSH access line Codemagic gives you:

   ```bash
   ./cm-setup.sh 'curl https://api.codemagic.io//ssh-access/.../ssh_access_script.sh | bash'
   ```

   This sends the Google API key from your local opencode login, packs `Bip-Hack/bib` with your local `gh` login, and runs `bootstrap.sh` again to clone and build bib.
3. `./cm-setup.sh ssh` opens a shell. `./cm-setup.sh log` follows the setup log.

## What ends up on the Mac

- Homebrew `llama.cpp`, `uv`, `node`; opencode (`google/gemini-4-neon` by default)
- `~/bib` with the AX helper, the Python 3.12 engine venv, `buddy-ui` deps and `Bib.app` built
- Base model `~/.cache/plov-models/Qwen3.5-2B-Q4_K_M.gguf`
- Run bib with `cd ~/bib && ./start-sample.sh`

No secrets live in this repo. The Google key sits in `~/.bib-secrets` and opencode's `auth.json` on the build machine only, and is gone when the machine is wiped.
