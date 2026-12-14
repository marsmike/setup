#!/bin/bash
# coding-agents.sh — the one way the coding agents are installed and updated,
# identical on macOS and Linux.
#
#   agent     installed by                                  runs from                  updated by
#   claude    claude.ai/install.sh (native build)           ~/.local/bin/claude        claude update
#   codex     chatgpt.com/codex/install.sh (native build)   ~/.local/bin/codex         codex update
#   agy       antigravity.google/cli/install.sh             ~/.local/bin/agy           agy update
#   opencode  opencode.ai/v2/install --no-modify-path       ~/.opencode/bin/opencode   opencode upgrade
#   gemini    bun add -g @google/gemini-cli                 ~/.bun/bin/gemini          bun add -g …@latest
#   pi        bun add -g @earendil-works/pi-coding-agent    ~/.bun/bin/pi              bun add -g …@latest
#
# No Homebrew, npm or nvm copies: those differ between macOS and Linux, a Node
# version switch under nvm silently drops npm globals, and two copies on PATH
# make the version you run depend on PATH order. `migrate` removes them.
# ~/.opencode/bin is put on PATH by the dotfiles (~/.zshenv), so no installer
# here edits a shell file.
#
# Usage:
#   coding-agents.sh install    install the missing ones (mac/ and ubuntu/01_basics.sh)
#   coding-agents.sh update     update every one (daily: the agents-update job from the dotfiles)
#   coding-agents.sh migrate    remove Homebrew/npm/bun copies of codex, opencode, gemini and pi, then install
#   coding-agents.sh status     where each one runs from, its version, and whether that is the expected place
#   coding-agents.sh <cmd> codex opencode    limit to some agents
set -u

export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.bun/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"
ALL_AGENTS="claude codex agy opencode gemini pi"

expected_path() {
  case "$1" in
    claude | codex | agy) echo "$HOME/.local/bin/$1" ;;
    opencode) echo "$HOME/.opencode/bin/opencode" ;;
    gemini | pi) echo "$HOME/.bun/bin/$1" ;;
  esac
}

bun_package() {
  case "$1" in
    gemini) echo "@google/gemini-cli" ;;
    pi) echo "@earendil-works/pi-coding-agent" ;;
  esac
}

version_of() { "$1" --version 2>/dev/null | head -1 | tr -d '\r'; }

install_one() {
  case "$1" in
    claude) curl -fsSL https://claude.ai/install.sh | bash ;;
    codex) curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=true sh ;;
    agy) curl -fsSL https://antigravity.google/cli/install.sh | bash ;;
    opencode) curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path ;;
    gemini | pi)
      command -v bun >/dev/null || { echo "bun is missing (01_basics.sh installs it)" >&2; return 1; }
      bun add -g "$(bun_package "$1")@latest"
      ;;
  esac
}

update_one() {
  case "$1" in
    claude) claude update ;;
    codex) codex update ;;
    agy) agy update ;;
    opencode) opencode upgrade ;;
    # @latest, not `bun update -g`: update keeps the saved range and never crosses a major version.
    gemini | pi) bun add -g "$(bun_package "$1")@latest" ;;
  esac
}

# Copies that are not the expected one: Homebrew, npm (any nvm Node), bun's codex, stray symlinks.
remove_others() {
  local a="$1"
  if command -v brew >/dev/null; then
    case "$a" in
      codex) brew list --cask codex >/dev/null 2>&1 && brew uninstall --cask codex ;;
      opencode) brew list --formula opencode >/dev/null 2>&1 && brew uninstall --formula opencode ;;
      gemini) brew list --formula gemini-cli >/dev/null 2>&1 && brew uninstall --formula gemini-cli ;;
      pi) brew list --formula pi-coding-agent >/dev/null 2>&1 && brew uninstall --formula pi-coding-agent ;;
    esac
  fi
  local npm_pkgs=""
  case "$a" in
    codex) npm_pkgs="@openai/codex" ;;
    gemini) npm_pkgs="@google/gemini-cli" ;;
    pi) npm_pkgs="@earendil-works/pi-coding-agent @mariozechner/pi-coding-agent" ;;
  esac
  if [ -n "$npm_pkgs" ]; then
    local npm_bin
    for npm_bin in "$HOME"/.nvm/versions/node/*/bin/npm /opt/homebrew/bin/npm /usr/local/bin/npm; do
      [ -x "$npm_bin" ] || continue
      local p
      for p in $npm_pkgs; do
        [ -d "$(dirname "$(dirname "$npm_bin")")/lib/node_modules/$p" ] || continue
        echo "removing npm $p ($npm_bin)"
        PATH="$(dirname "$npm_bin"):$PATH" "$npm_bin" uninstall -g "$p" >/dev/null
      done
    done
  fi
  if [ "$a" = codex ] && [ -e "$HOME/.bun/bin/codex" ]; then
    echo "removing bun @openai/codex"
    bun remove -g @openai/codex >/dev/null
  fi
  if [ "$a" = opencode ] && [ -L "$HOME/.local/bin/opencode" ]; then
    echo "removing symlink ~/.local/bin/opencode"
    rm -f "$HOME/.local/bin/opencode"
  fi
  return 0
}

status_one() {
  local a="$1" want found mark
  want="$(expected_path "$a")"
  found="$(command -v "$a" 2>/dev/null || true)"
  if [ "$found" = "$want" ]; then mark="ok"; elif [ -z "$found" ]; then mark="MISSING"; else mark="WRONG PLACE"; fi
  printf '%-9s %-12s %-28s %s\n' "$a" "$mark" "$(version_of "$a")" "${found:-—}"
}

cmd="${1:-status}"
shift || true
agents="${*:-$ALL_AGENTS}"
failed=""

case "$cmd" in
  install)
    for a in $agents; do
      if [ -x "$(expected_path "$a")" ]; then
        echo "$a: already installed ($(version_of "$a"))"
      else
        echo "== installing $a"
        install_one "$a" || failed="$failed $a"
      fi
    done
    ;;
  migrate)
    for a in $agents; do
      echo "== $a"
      remove_others "$a"
      [ -x "$(expected_path "$a")" ] || install_one "$a" || failed="$failed $a"
    done
    hash -r
    "$0" status $agents
    ;;
  update)
    echo "== $(date '+%F %T') updating:$(printf ' %s' $agents)"
    for a in $agents; do
      if [ ! -x "$(expected_path "$a")" ]; then
        echo "$a: not installed the expected way, skipped (run: coding-agents.sh migrate $a)"
        failed="$failed $a"
        continue
      fi
      before="$(version_of "$a")"
      # No TTY under launchd/systemd; feed nothing so a prompt can't hang the job.
      if out="$(update_one "$a" </dev/null 2>&1)"; then
        after="$(version_of "$a")"
        if [ "$before" = "$after" ]; then echo "$a: up to date ($after)"; else echo "$a: $before -> $after"; fi
      else
        echo "$a: update FAILED"
        printf '%s\n' "$out" | tail -5 | sed 's/^/    /'
        failed="$failed $a"
      fi
    done
    ;;
  status)
    for a in $agents; do status_one "$a"; done
    ;;
  *)
    sed -n '2,25p' "$0"
    exit 2
    ;;
esac

if [ -n "$failed" ]; then
  echo "failed:$failed" >&2
  exit 1
fi
