#!/usr/bin/env bash
# =============================================================================
# glab-auth-guard.sh
# PostToolUse / PostToolUseFailure hook — detects GitLab authentication errors
# in glab output
# =============================================================================
#
# Input (https://code.claude.com/docs/en/hooks):
#   PostToolUse         tool_response: the Bash result, an object with stdout
#                       and stderr (or the error text as a string)
#   PostToolUseFailure  error: the failure text, e.g. "Exit code 1\n..."
#
# Auth patterns checked (case-insensitive):
#   - "You are not logged in"
#   - "401 Unauthorized" (never a bare "401": it also matches issue and MR
#     numbers, pipeline IDs, line numbers, ...)
#   - "failed to authenticate"
#   - "authentication required"
#   - "run glab auth login"
#   - "no GitLab token"
#   - "could not authenticate"
#
# Returns:
#   hookSpecificOutput.additionalContext, under the event that fired, if an
#   auth error is found; nothing otherwise.
#
# Requires jq. Without it the hook prints a warning on stderr and exits 1, a
# non-blocking error: the glab command itself is not affected.
# =============================================================================

set -euo pipefail

if ! command -v jq >/dev/null 2>&1; then
  echo "glab-auth-guard: jq is not installed, so glab authentication errors are not detected." >&2
  exit 1
fi

INPUT="$(cat)"

# The plugin's hooks.json only runs this for glab commands (`if: "Bash(glab *)"`).
# Check again so a manual install without that filter stays quiet on other commands.
CMD="$(jq -r '.tool_input.command // ""' <<<"$INPUT" 2>/dev/null)" || exit 0
grep -qE '(^|[^[:alnum:]_.-])glab([^[:alnum:]_-]|$)' <<<"$CMD" || exit 0

EVENT="$(jq -r '.hook_event_name // ""' <<<"$INPUT")"
[[ "$EVENT" == "PostToolUseFailure" ]] || EVENT="PostToolUse"

OUTPUT="$(jq -r '
  [ .error,
    (.tool_response | if type == "object" then .stdout, .stderr else . end)
  ] | map(select(type == "string")) | join("\n")
' <<<"$INPUT")"

if grep -qiE 'you are not logged in|401 unauthorized|failed to authenticate|authentication required|run glab auth login|no gitlab token|could not authenticate' <<<"$OUTPUT"; then
  jq -n --arg event "$EVENT" --arg context "The last glab command failed with an authentication error. Ask the user if they want to authenticate now, then use the auth skill (/glab-skills:auth, or /auth when installed by hand), or suggest: glab auth login." '{
    hookSpecificOutput: { hookEventName: $event, additionalContext: $context }
  }'
fi

exit 0
