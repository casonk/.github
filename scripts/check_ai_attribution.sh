#!/usr/bin/env bash
# Fail when commit messages, or a pull-request title or body, attribute work
# to an AI model, agent, or tool.
#
# Portfolio rule 13: AI involvement is disclosed once per repository in
# CONTRIBUTING.md and nowhere else. Human co-authors stay welcome.
#
# The names and the four patterns are the same text as
# traction-control/scripts/git-hooks/commit-msg. Keep the two copies identical.
# Commit messages drop lines that start with #, matching that hook (git comment
# templates). A pull-request title and body keep those lines, because there a
# leading # is a markdown heading.
#
# Usage:
#   check_ai_attribution.sh --message-file PATH   # one commit message
#   check_ai_attribution.sh --text-file PATH      # pull-request title or body
#   check_ai_attribution.sh --commits A..B [--repo PATH]
# With no arguments, read the GitHub Actions event ($GITHUB_EVENT_PATH).
set -euo pipefail

# BEGIN attribution-patterns
ai_names='claude|anthropic|chatgpt|openai|copilot|codex|gemini|cursor|aider|devin|windsurf|grok|antigravity'
# END attribution-patterns

scan_file() {
  local strip="$1"
  local label="$2"
  local file="$3"
  local target="$file"
  local filtered=""
  if [ "${strip}" = yes ]; then
    filtered="$(mktemp)"
    grep -v '^#' "${file}" >"${filtered}" || true
    target="${filtered}"
  fi
  # BEGIN attribution-patterns
  local offending
  offending="$(
    grep -inE \
      -e "^[[:space:]]*co-authored-by:.*(${ai_names}|noreply@anthropic\\.com)" \
      -e '^[[:space:]]*(claude-session|assisted-by|generated-by|ai-assisted|ai-generated)[a-z-]*:' \
      -e "(generated|created|written|authored|assisted|made)[[:space:]]+(with|by)[[:space:]]+(\\[)?(${ai_names})" \
      -e 'claude\.ai/code|claude\.com/claude-code' \
      "${target}" || true
  )"
  # END attribution-patterns
  if [ -n "${filtered}" ]; then
    rm -f "${filtered}"
  fi
  if [ -n "${offending}" ]; then
    {
      echo "attribution: refusing ${label} that attributes the work to an AI tool."
      echo "  Portfolio rule 13: disclose AI involvement once per repository in CONTRIBUTING.md."
      printf '%s\n' "${offending}" | sed 's/^/    /'
    } >&2
    return 1
  fi
}

scan_commits() {
  local repo="$1"
  local range="$2"
  local log
  log="$(mktemp)"
  if ! git -C "${repo}" log --format='%B' "${range}" >"${log}"; then
    echo "attribution: cannot read commits ${range} in ${repo}" >&2
    rm -f "${log}"
    return 1
  fi
  if [ ! -s "${log}" ]; then
    rm -f "${log}"
    return 0
  fi
  local status=0
  scan_file yes "commit messages in ${range}" "${log}" || status=$?
  rm -f "${log}"
  return "${status}"
}

actions_mode() {
  local work base head before after name failed range
  work="$(mktemp -d)"
  python3 - "${GITHUB_EVENT_PATH}" "${work}" <<'PY'
import json
import sys
from pathlib import Path

event = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
pull_request = event.get("pull_request") or {}
work = Path(sys.argv[2])
(work / "title").write_text(pull_request.get("title") or "", encoding="utf-8")
(work / "body").write_text(pull_request.get("body") or "", encoding="utf-8")
base = (pull_request.get("base") or {}).get("sha") or ""
head = (pull_request.get("head") or {}).get("sha") or ""
before = event.get("before") or ""
after = event.get("after") or ""
(work / "meta").write_text(f"{base}\n{head}\n{before}\n{after}\n", encoding="utf-8")
PY
  {
    IFS= read -r base
    IFS= read -r head
    IFS= read -r before
    IFS= read -r after
  } <"${work}/meta"
  name="${GITHUB_EVENT_NAME:-}"
  failed=0
  if [ -n "${base}" ] && [ -n "${head}" ]; then
    scan_file no "pull-request title" "${work}/title" || failed=1
    scan_file no "pull-request description" "${work}/body" || failed=1
    range="${base}..${head}"
  elif [ -n "${after}" ]; then
    case "${before}" in
      "" | 0000000000000000000000000000000000000000) range="${after}" ;;
      *) range="${before}..${after}" ;;
    esac
  else
    echo "attribution: this event (${name:-unknown}) has no commits to check" >&2
    rm -rf "${work}"
    exit 1
  fi
  scan_commits "${GITHUB_WORKSPACE:-.}" "${range}" || failed=1
  rm -rf "${work}"
  exit "${failed}"
}

usage() {
  sed -n '2,16p' "$0" >&2
}

repo="."
failed=0
saw_input=0

while [ $# -gt 0 ]; do
  case "$1" in
    --message-file)
      saw_input=1
      scan_file yes "commit message ${2}" "${2}" || failed=1
      shift 2
      ;;
    --text-file)
      saw_input=1
      scan_file no "text ${2}" "${2}" || failed=1
      shift 2
      ;;
    --commits)
      saw_input=1
      scan_commits "${repo}" "${2}" || failed=1
      shift 2
      ;;
    --repo)
      repo="$2"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage
      exit 2
      ;;
  esac
done

if [ "${saw_input}" -eq 0 ]; then
  if [ -n "${GITHUB_EVENT_PATH:-}" ]; then
    actions_mode
  fi
  usage
  exit 2
fi

exit "${failed}"
