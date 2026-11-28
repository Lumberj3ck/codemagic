#!/usr/bin/env bash
# Runs on your own machine. Prepares the current Codemagic Mac over SSH.
#
#   ./cm-setup.sh '<the "curl https://api.codemagic.io/.../ssh_access_script.sh | bash" line or just the URL>'
#   ./cm-setup.sh ssh        # open a shell on the last prepared machine
#   ./cm-setup.sh log        # follow ~/bootstrap.log on that machine
#
# Secrets never go into this repo: the Google key is read from this machine's
# opencode login, and bib is cloned here with your gh login and sent as a bundle.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/codemagic"
mkdir -p "$STATE" && chmod 700 "$STATE"

ssh_cmd() {
  local target port
  target="$(sed -n 1p "$STATE/target")"; port="$(sed -n 2p "$STATE/target")"
  SSH=(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
       -o ServerAliveInterval=30 -i "$STATE/key" -p "$port" "$target")
}

case "${1:-}" in
  ssh) ssh_cmd; exec "${SSH[@]}" -t ;;
  log) ssh_cmd; exec "${SSH[@]}" 'tail -n 50 -f ~/bootstrap.log' ;;
  ""|-h|--help) sed -n '2,10p' "$0"; exit 0 ;;
esac

URL="$(grep -oE 'https://api\.codemagic\.io/+ssh-access/[^ ]+/ssh_access_script\.sh' <<<"$1" || true)"
[ -n "$URL" ] || { echo "No Codemagic SSH access URL found in the argument"; exit 1; }

echo "[cm] fetching SSH access for this build"
curl -fsSL "$URL" -o "$STATE/access.sh"
( umask 077; sed -n '/-----BEGIN/,/-----END/p' "$STATE/access.sh" > "$STATE/key" )
line="$(grep -E '^ssh ' "$STATE/access.sh")"
printf '%s\n%s\n' "$(grep -oE '[A-Za-z0-9_.-]+@[0-9.]+' <<<"$line")" \
                  "$(grep -oE -- '-p [0-9]+' <<<"$line" | awk '{print $2}')" > "$STATE/target"
ssh_cmd
"${SSH[@]}" true || { echo "[cm] cannot reach the machine; is the build still running?"; exit 1; }

echo "[cm] sending Google key from opencode login"
GKEY="${GOOGLE_API_KEY:-$(jq -r '.google.key // empty' "$HOME/.local/share/opencode/auth.json")}"
[ -n "$GKEY" ] || { echo "[cm] no Google key in ~/.local/share/opencode/auth.json"; exit 1; }
"${SSH[@]}" 'umask 077; cat > ~/.bib-secrets' <<<"GOOGLE_API_KEY=$GKEY"

echo "[cm] packing Bip-Hack/bib"
BIB="$STATE/bib"
GIT=(git -c credential.helper= -c credential.helper='!gh auth git-credential')
if [ -d "$BIB/.git" ]; then
  "${GIT[@]}" -C "$BIB" fetch -q origin main && git -C "$BIB" reset -q --hard origin/main
else
  "${GIT[@]}" clone -q https://github.com/Bip-Hack/bib.git "$BIB"
fi
git -C "$BIB" bundle create -q "$STATE/bib.bundle" main
"${SSH[@]}" 'cat > ~/bib.bundle' < "$STATE/bib.bundle"

echo "[cm] running bootstrap (log: ./cm-setup.sh log)"
"${SSH[@]}" 'bash -s' < "$HERE/bootstrap.sh"

echo
echo "[cm] ready. Shell into it with: $HERE/cm-setup.sh ssh"
