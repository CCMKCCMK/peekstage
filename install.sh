#!/bin/bash
# Installs PeekStage for this user: app, `peekstage` command and agent skill.
#   curl -fsSL https://raw.githubusercontent.com/CCMKCCMK/peekstage/main/install.sh | bash
#   ./install.sh              from a clone
#   ./install.sh --uninstall  takes everything away again, permissions included
set -euo pipefail
repo=https://github.com/CCMKCCMK/peekstage
app="$HOME/Applications/PeekStage.app"
bin="$HOME/.local/bin"
skills=("$HOME/.claude/skills" "$HOME/.agents/skills")   # Claude Code; Codex and others

if [[ "${1:-}" == --uninstall ]]; then
  [[ -x "$bin/peekstage" ]] && { "$bin/peekstage" login off; "$bin/peekstage" off; } >/dev/null || true
  rm -rf "$app" "$bin/peekstage" "${skills[@]/%//peekstage}" "$HOME/Library/Application Support/PeekStage"
  tccutil reset All local.peekstage >/dev/null 2>&1 || true
  echo "PeekStage is gone."; exit
fi

[[ "$(uname)" == Darwin ]] || { echo "PeekStage needs a Mac. For Windows look at https://github.com/skulitom/Anode"; exit 1; }
(( $(sw_vers -productVersion | cut -d. -f1) >= 14 )) || { echo "PeekStage needs macOS 14 or later."; exit 1; }
xcode-select -p >/dev/null 2>&1 || { echo "First install Apple's command line tools: xcode-select --install"; exit 1; }

here="$(cd "$(dirname "${BASH_SOURCE[0]:-}")" 2>/dev/null && pwd || true)"
if [[ ! -f "$here/Sources/Stage.swift" ]]; then
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  git clone -q --depth 1 $repo "$t/peekstage"
  here="$t/peekstage"
fi
"$here/build.sh"

[[ -x "$bin/peekstage" ]] && "$bin/peekstage" off >/dev/null || true
mkdir -p "$HOME/Applications" "$bin"
rm -rf "$app"; cp -R "$here/build/PeekStage.app" "$app"
ln -sf "$app/Contents/Resources/peekstage" "$bin/peekstage"
for s in "${skills[@]}"; do mkdir -p "$s/peekstage"; cp "$here/skills/peekstage/SKILL.md" "$s/peekstage/"; done

echo
if [[ -z "${PEEKSTAGE_NO_SETUP:-}" ]]; then "$bin/peekstage" setup; echo; fi   # opens the two macOS permission prompts
case ":$PATH:" in *":$bin:"*) ;; *) echo "Add $bin to your PATH, or call $bin/peekstage." ;; esac
command -v cua-driver >/dev/null || echo "To let an agent click and type there, add Cua Driver: https://github.com/trycua/cua"
echo "Installed. Turn on PeekStage in the two System Settings lists, then try: peekstage off; peekstage open Calculator; peekstage view"
