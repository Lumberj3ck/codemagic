#!/usr/bin/env bash
# Sets up a fresh Codemagic Mac for bib development. Safe to run again.
#
# Without secrets it installs the toolchain, opencode and the base model.
# When cm-setup.sh has sent ~/.bib-secrets and ~/bib.bundle, it also signs
# opencode in to Google and clones and builds bib in ~/bib.
set -uo pipefail

LOG="$HOME/bootstrap.log"
exec > >(tee -a "$LOG") 2>&1

# The build step and cm-setup.sh can both start this; run one at a time.
LOCK="$HOME/.bootstrap.lock"
until mkdir "$LOCK" 2>/dev/null; do echo "[bootstrap] another run is active, waiting..."; sleep 5; done
trap 'rmdir "$LOCK"' EXIT

step() { echo; echo "[bootstrap] === $* ==="; }
try() { "$@" || { echo "[bootstrap] FAILED: $*"; FAILURES+=("$*"); }; }
FAILURES=()

eval "$(/opt/homebrew/bin/brew shellenv)"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1
export PATH="$HOME/.opencode/bin:$PATH"

step "Shell environment"
# .zshenv is read by every zsh, including non-interactive ssh commands.
cat > "$HOME/.zshenv" <<'EOF'
eval "$(/opt/homebrew/bin/brew shellenv)"
export PATH="$HOME/.opencode/bin:$PATH"
if [ -f "$HOME/.bib-secrets" ]; then
  set -a; . "$HOME/.bib-secrets"; set +a
  export GOOGLE_GENERATIVE_AI_API_KEY="${GOOGLE_API_KEY:-}"
fi
EOF

step "Homebrew packages"
for formula in llama.cpp uv node; do
  brew list --formula "$formula" >/dev/null 2>&1 || try brew install "$formula"
done

step "opencode"
if ! command -v opencode >/dev/null 2>&1; then
  try bash -c 'curl -fsSL https://opencode.ai/install | bash'
fi
opencode --version || true

mkdir -p "$HOME/.config/opencode"
cat > "$HOME/.config/opencode/opencode.json" <<'EOF'
{
  "$schema": "https://opencode.ai/config.json",
  "model": "google/gemini-4-neon",
  "small_model": "google/gemini-3.8-flash"
}
EOF

if [ -f "$HOME/.bib-secrets" ]; then
  set -a; . "$HOME/.bib-secrets"; set +a
fi
if [ -n "${GOOGLE_API_KEY:-}" ]; then
  mkdir -p "$HOME/.local/share/opencode"
  ( umask 077
    printf '{\n  "google": {\n    "type": "api",\n    "key": "%s"\n  }\n}\n' "$GOOGLE_API_KEY" \
      > "$HOME/.local/share/opencode/auth.json" )
  echo "[bootstrap] opencode: Google provider configured"
else
  echo "[bootstrap] opencode: no GOOGLE_API_KEY yet (run cm-setup.sh from your machine)"
fi

step "Base model (Qwen3.5-2B, ~1.3 GB)"
MODEL_DIR="$HOME/.cache/plov-models"
MODEL="$MODEL_DIR/Qwen3.5-2B-Q4_K_M.gguf"
mkdir -p "$MODEL_DIR"
download_model() {
  curl -fL -sS -C - -o "$MODEL.part" \
    "https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/main/Qwen3.5-2B-Q4_K_M.gguf" \
    && mv "$MODEL.part" "$MODEL"
}
[ -f "$MODEL" ] || try download_model
ls -lh "$MODEL" 2>/dev/null || true

step "bib source"
BIB="$HOME/bib"
if [ -f "$HOME/bib.bundle" ]; then
  if [ -d "$BIB/.git" ]; then
    try git -C "$BIB" pull -q --ff-only "$HOME/bib.bundle" main
  else
    try git clone -q -b main "$HOME/bib.bundle" "$BIB"
    git -C "$BIB" remote set-url origin https://github.com/Bip-Hack/bib.git
  fi
fi

if [ -d "$BIB/.git" ]; then
  git -C "$BIB" log --oneline -1

  step "bib: native AX helper"
  mkdir -p "$BIB/engine/bin"
  try swiftc -O "$BIB/engine/ax_helper.swift" -o "$BIB/engine/bin/plov-ax"

  step "bib: Python 3.12 engine venv"
  if [ ! -x "$BIB/engine/.venv/bin/uvicorn" ]; then
    try bash -c "cd '$BIB/engine' && uv venv -q --python 3.12 .venv"
  fi
  try uv pip install -q --python "$BIB/engine/.venv/bin/python" -r "$BIB/engine/requirements.txt" pytest anyio

  step "bib: buddy-ui"
  try npm --prefix "$BIB/buddy-ui" ci --no-audit --no-fund --loglevel=error

  step "bib: macOS app bundle"
  try "$BIB/app/make-bundle.sh"
else
  echo "[bootstrap] bib not present yet (run cm-setup.sh from your machine)"
fi

step "Done"
if [ ${#FAILURES[@]} -eq 0 ]; then
  echo "[bootstrap] all steps succeeded"
else
  printf '[bootstrap] failed step: %s\n' "${FAILURES[@]}"
fi
echo "[bootstrap] run bib:  cd ~/bib && ./start-sample.sh"
echo "[bootstrap] opencode: cd ~/bib && opencode"
