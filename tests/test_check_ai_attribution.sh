#!/usr/bin/env bash
# Contract tests for scripts/check_ai_attribution.sh.
# Forbidden phrases are assembled from fragments so this file does not itself
# carry the text the check refuses.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="${SCRIPT_DIR}/../scripts/check_ai_attribution.sh"
HOOK="${SCRIPT_DIR}/../../traction-control/scripts/git-hooks/commit-msg"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/attribution-check.XXXXXX")"
trap 'rm -rf "${TEST_ROOT}"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok - $*"; }

co="Co-Auth""ored-By"
who="Cla""ude"
mail="noreply@anth""ropic.com"
sess="Cla""ude-Session"
gen="Gener""ated with"
link_host="cla""ude.ai/code"

refused_file() {
  local mode="$1"
  local text="$2"
  local why="$3"
  local path="${TEST_ROOT}/text"
  printf '%s\n' "${text}" >"${path}"
  if bash "${CHECK}" "${mode}" "${path}" >/dev/null 2>"${TEST_ROOT}/err"; then
    fail "should refuse (${mode}): ${why}"
  fi
  pass "refuses ${why}"
}

allowed_file() {
  local mode="$1"
  local text="$2"
  local why="$3"
  local path="${TEST_ROOT}/text"
  printf '%s\n' "${text}" >"${path}"
  bash "${CHECK}" "${mode}" "${path}" >/dev/null 2>"${TEST_ROOT}/err" || fail "should allow (${mode}): ${why}"
  pass "allows ${why}"
}

refused_file --message-file "$(printf 'feat: x\n\n%s: %s <%s>' "${co}" "${who}" "${mail}")" "an AI co-author trailer"
refused_file --message-file "$(printf 'feat: x\n\n%s: Some Bot <%s>' "${co}" "${mail}")" "an Anthropic noreply address"
refused_file --message-file "$(printf 'feat: x\n\n%s: https://example.test/s/1' "${sess}")" "a session trailer"
refused_file --message-file "$(printf 'feat: x\n\n%s [%s Code](https://example.test)' "${gen}" "${who}")" "a generated-with footer"
refused_file --message-file "$(printf 'feat: x\n\nAssisted-by: some tool')" "an assisted-by trailer"
refused_file --message-file "$(printf 'feat: x\n\nsee https://%s/session_1' "${link_host}")" "a hosted session link"
refused_file --text-file "$(printf '# %s %s' "${gen}" "${who}")" "a markdown heading in a pull-request body"

allowed_file --message-file "$(printf 'feat: x\n\n%s: Real Person <person@example.com>' "${co}")" "a human co-author"
allowed_file --message-file "docs: explain how the ${who} API client retries" "an ordinary mention of a model name"
allowed_file --message-file "fix: keep the cursor visible after a resize" "unrelated words that resemble tool names"
# A commit-message comment line is the git template, matching the local hook.
allowed_file --message-file "$(printf 'feat: x\n#%s %s' "${gen}" "${who}")" "a hash comment inside a commit message"

repo="${TEST_ROOT}/repo"
git init -q -b feature "${repo}"
git -C "${repo}" config user.email t@example.com
git -C "${repo}" config user.name t
git -C "${repo}" commit -q --allow-empty -m "feat: clean"
bash "${CHECK}" --repo "${repo}" --commits "feature" >/dev/null || fail "the clean commit should pass"
pass "allows a clean commit"

bad="$(printf 'feat: x\n\n%s: %s <%s>' "${co}" "${who}" "${mail}")"
printf '%s\n' "${bad}" >"${TEST_ROOT}/msg"
# --no-verify: this machine's commit-msg hook would refuse the fixture, and the
# check under test has to see the commit object either way.
git -C "${repo}" commit -q --allow-empty --no-verify -F "${TEST_ROOT}/msg"
if bash "${CHECK}" --repo "${repo}" --commits "HEAD~1..HEAD" >/dev/null 2>"${TEST_ROOT}/err"; then
  fail "the commit range should refuse the new commit"
fi
pass "refuses a commit range that contains an AI trailer"

event_repo="${TEST_ROOT}/event-repo"
git init -q -b feature "${event_repo}"
git -C "${event_repo}" config user.email t@example.com
git -C "${event_repo}" config user.name t
git -C "${event_repo}" commit -q --allow-empty -m "feat: base"
event_base="$(git -C "${event_repo}" rev-parse HEAD)"
git -C "${event_repo}" commit -q --allow-empty -m "feat: head"
event_head="$(git -C "${event_repo}" rev-parse HEAD)"
python3 - "${TEST_ROOT}/event.json" "${event_base}" "${event_head}" "$(printf '%s %s' "${gen}" "${who}")" <<'PY'
import json
import sys

path, base, head, title = sys.argv[1:]
with open(path, "w", encoding="utf-8") as handle:
    json.dump(
        {
            "pull_request": {
                "title": title,
                "body": "Ordinary description.",
                "base": {"sha": base},
                "head": {"sha": head},
            }
        },
        handle,
    )
PY
if GITHUB_EVENT_PATH="${TEST_ROOT}/event.json" GITHUB_EVENT_NAME=pull_request \
  GITHUB_WORKSPACE="${event_repo}" bash "${CHECK}" >/dev/null 2>"${TEST_ROOT}/err"; then
  fail "an event title should refuse"
fi
pass "refuses a pull-request title from the Actions event"

if [ -f "${HOOK}" ]; then
  normalize() {
    grep -E "^ai_names=|^[[:space:]]*-e " "$1" \
      | sed -E 's/^[[:space:]]+//; s/[[:space:]]*\\[[:space:]]*$//; s/[[:space:]]*\|\| true[[:space:]]*$//'
  }
  if ! diff -u <(normalize "${HOOK}") <(normalize "${CHECK}") >/tmp/attribution-pattern.diff; then
    cat /tmp/attribution-pattern.diff >&2
    fail "attribution patterns drifted from the commit-msg hook"
  fi
  rm -f /tmp/attribution-pattern.diff
  pass "patterns match the commit-msg hook"
else
  pass "commit-msg hook not beside this checkout; pattern sync skipped"
fi

echo "all attribution check tests passed"
