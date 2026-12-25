#!/usr/bin/env bash
# Claude Code hook: after an edit to the engine (src/*.v) or the simulator (tools/engine.js), run the
# quick verification and hand any failure back to Claude. Other edits are ignored.
# Switched on in .claude/settings.json (see verification/README.md). Reads the hook's JSON on stdin.
file=$(sed -n 's/.*"file_path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1 | sed 's/\\\\/\//g; s/\\/\//g')
case "/$file" in
  */src/*.v|*/tools/engine.js) ;;
  *) exit 0 ;;
esac
cd "$(dirname "$0")/.." || exit 0
if command -v wsl.exe >/dev/null 2>&1; then          # Windows: the tools live in WSL
  p=$(pwd -W 2>/dev/null || pwd)
  wp="/mnt/$(printf '%s' "${p:0:1}" | tr 'A-Z' 'a-z')${p:2}"
  out=$(set -o pipefail; wsl.exe -e bash -lc "cd '$wp' && bash verification/verify.sh quick" 2>&1 | tr -d '\0\r'); rc=$?   # pipefail: the exit code of verify.sh, not of tr
else
  out=$(bash verification/verify.sh quick 2>&1); rc=$?
fi
if [ "$rc" -ne 0 ]; then
  { echo "Quick verification FAILED after the edit to $file. Triage it as .claude/agents/verifier.md says (do not weaken a check):"; printf '%s\n' "$out" | tail -40; } >&2
  exit 2                                             # exit 2: Claude Code shows this to Claude
fi
printf '%s\n' "$out" | tail -3
