#!/usr/bin/env bash
set -euo pipefail

# Pre-push gate for GitHub Copilot CLI: blocks git push unless /codereview
# has passed for the current diff. Registered as a preToolUse hook via
# ~/.copilot/hooks/zatpilot-env.json, written by zatpilot.env-install.sh.
#
# Wire format (Copilot CLI hooks):
#   stdin:  JSON with .toolName and .toolArgs. The shell tool is named
#           "bash" on macOS and Linux and "powershell" on Windows; the
#           toolName filter matches both. toolArgs is documented as a
#           JSON-encoded STRING containing the tool input (so it must be
#           parsed twice); an object form is tolerated defensively. The
#           command is read from .command, then .script, then any string
#           value in the payload, so a renamed key over-gates (a needless
#           review) instead of silently opening the gate.
#   stdout: JSON decision {"permissionDecision":"allow"|"deny",
#           "permissionDecisionReason":"..."} with exit 0. The reason on a
#           deny is shown to the model; it carries the instruction to run
#           /codereview.
#   No output with exit 0 means the hook abstains and normal permission
#   handling applies. Exit 2 is an unconditional deny (used only for
#   infrastructure failure, where the gate cannot see what it guards).
#
# Decision contract, in the order the checks run:
#   toolName is not a shell tool            -> abstain (silent exit 0)
#   gh repo create ... --push               -> deny JSON (push it separately)
#   command is not a git push               -> abstain (silent exit 0)
#   a statement before the push, or a
#     second push in the same command       -> deny JSON (run it on its own);
#                                              skip marker left in place
#   tag-only push                           -> abstain (no code content)
#   not inside a git repository             -> abstain (not our concern)
#   skip marker present                     -> allow JSON, marker consumed
#   empty diff, but tracked files differ
#     from HEAD (edits undo commits)        -> deny JSON listing the files
#   nothing to review (empty diff)          -> abstain, note on stderr
#   marker matches, reviewed changes
#     not committed                         -> deny JSON listing the files
#   marker matches, all committed           -> allow JSON, marker kept
#   no valid marker                         -> deny JSON with coaching text
#   marker tooling broken, payload garbled  -> stderr + exit 2 (fail closed)
#
# Caveat inherited from the Copilot hook runtime: hook TIMEOUTS fail open.
# This script does no network work and one diff-hash computation, so it
# stays far under the configured timeoutSec. See hooks/README.md.
#
# Marker file: ${XDG_CACHE_HOME:-${HOME}/.cache}/copilot-codereview/marker-<project-hash>
# Marker content: <diff-hash> (16 hex chars)
# Path is single-sourced via `codereview-marker path` and `codereview-marker
# skip-path`; this hook never constructs the marker location itself.

# --- git push detection ---
#
# Detect whether a shell command invokes "git push". A simple string-prefix
# check silently fails on common forms like `git -C <dir> push`, letting
# pushes bypass the gate entirely. This tokenizer walks the command string,
# finds each "git" token, skips git-level options that may precede the
# subcommand, and checks whether the first non-option token is "push".
#
# Git-level options that take a separate-space argument: -C, -c, --git-dir,
# --work-tree, --namespace, --exec-path, --super-prefix, --config-env.
# Any other --long or -short token is treated as a boolean flag or inline
# --key=value and consumed as a single token.
#
# Compound commands ("git add . && git push") are detected because the walker
# keeps looking for further "git" tokens after an earlier match fails; the
# push-first rule (push_is_alone_and_first) then refuses them. Before
# splitting, the command string is normalized (see _normalize_ops) so shell
# statement separators, control operators, and grouping parens (newline,
# ; && || | & and "(" ")") become standalone tokens. Without this, a
# tight-packed operator, newline, or subshell glues "git"/"push" to a
# neighbour ("echo hi;git push", "git push&", "(git push)", or a multi-line
# script whose last line is "git push"), the whitespace tokenizer never sees
# a bare "git"/"push" token, and a real code push silently bypasses the gate.
# The bias is deliberately toward over-detection: a false positive only
# triggers a needless review, whereas a missed push is a silent
# security-gate bypass.
#
# Remaining limitation (rare; the guard stays simple rather than embedding a
# shell parser): quoted paths containing whitespace, e.g. `git -C "/a b"
# push`, can be missed or misdetected (the tokenizer splits inside the quotes).

# Promote shell statement separators, control operators, and grouping parens
# (newline, ; && || | & and "(" ")") to standalone, whitespace-delimited
# tokens. Single-sourced so is_git_push and is_tag_only_push tokenize
# identically. Each operator CHARACTER is padded, so "&&" becomes "& &" and
# "||" becomes "| |"; that is harmless because the command-position checks
# accept the single-character operators too. A newline is a statement
# separator, so it is normalized to ";". Quote characters are stripped so a
# command wrapped for another shell (bash -lc "git push", pwsh -Command
# "git push", cmd /c "git push") still tokenizes into bare git and push
# tokens; without that a wrapped push silently bypasses the gate, which
# matters most on Windows where the CLI shell is PowerShell and wrapping is
# routine. The result is used only for detection; the hook never re-executes
# the command.
_normalize_ops() {
  local norm="$1"
  local nl=$'\n'
  norm="${norm//;/ ; }"
  norm="${norm//|/ | }"
  norm="${norm//&/ & }"
  norm="${norm//(/ ( }"
  norm="${norm//)/ ) }"
  # Line continuation: POSIX shells join backslash-newline, PowerShell joins
  # backtick-newline, and each is an ordinary character to the other shell
  # (`cd .\dir\` is a plain Windows path). The caller picks the form through
  # _NORM_MODE (raw: no join; bs; bt; default bs) and judges every form.
  case "${_NORM_MODE:-bs}" in
    bs) norm="${norm//\\$nl/ }" ;;
    bt) norm="${norm//\`$nl/ }" ;;
  esac
  norm="${norm//$nl/ ; }"
  norm="${norm//\"/ }"
  norm="${norm//\'/ }"
  printf '%s' "${norm}"
}

# Tokenize a command for detection into the global array _T (see
# _normalize_ops). The walks below all read _T, so they see the same tokens.
_tokenize() {
  _T=()
  # shellcheck disable=SC2206
  read -ra _T <<< "$(_normalize_ops "$1")"
}

# If _T[i] is in command position, print the index where its statement
# starts and return 0; otherwise return 1.
#
# A token is in command position if it is first, follows a shell operator,
# or is preceded only by transparent prefix tokens: VAR=value assignments;
# the prefix words env/command/exec/nohup/time/sudo/builtin/xargs; arg-taking
# process wrappers such as nice/ionice/setsid/stdbuf/caffeinate and the
# coreutils duration wrapper; the shell keywords if/then/else/elif/do/while/
# until; shell binaries that wrap a command string (bash/sh/pwsh/powershell/
# cmd, bare, with a POSIX or Windows path, or with an .exe suffix); absolute
# paths, including Windows drive paths such as C:\Program (the first half of
# a quoted path with a space); pure numeric or duration tokens like "60" or
# "5s" that are wrapper arguments; and option tokens starting with "-". So
# "echo git push", "echo 5 git push", and prose such as "docs should then git
# push" are not misread as pushes, while "env git push", "GIT_TRACE=1 git
# push", "nice -n 10 git push", "if git push; then", and "for r in a b; do git
# push; done" still gate. A keyword reaches a push only when it follows an
# operator itself, which is when the shell would run it. Bias stays toward
# over-detection.
# _normalize_ops has already promoted operators to standalone tokens even when
# the user wrote them tight-packed ("cmd1;git push"), across newlines, or in a
# subshell "(git push)".
_stmt_start() {
  local p=$(( $1 - 1 ))
  while (( p >= 0 )); do
    case "${_T[p]}" in
      "&&"|"||"|";"|"|"|"&"|"("|"{"|"!") break ;;
      env|command|exec|nohup|time|sudo|builtin|xargs|nice|ionice|setsid|stdbuf|caffeinate|timeout) ;;
      if|then|else|elif|do|while|until) ;;
      bash|sh|zsh|ksh|dash|pwsh|powershell|cmd) ;;
      # *sh.exe also covers bash.exe, zsh.exe, and pwsh.exe.
      *sh.exe|*powershell.exe|*cmd.exe|*/bash|*/sh|*/pwsh|*\\bash|*\\sh|*\\pwsh) ;;
      /*|[A-Za-z]:[\\/]*) ;;
      -*) ;;
      *)
        if [[ ! "${_T[p]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= && ! "${_T[p]}" =~ ^[0-9]+[smhd]?$ ]]; then
          return 1
        fi ;;
    esac
    p=$((p - 1))
  done
  printf '%s\n' "$((p + 1))"
}

# True when a token names git: bare, by POSIX or Windows path, or with an
# .exe suffix, in any letter case (Windows file names ignore case).
_is_git_token() {
  local b="${1##*/}"
  b="${b##*\\}"
  case "${b}" in
    [gG][iI][tT]|[gG][iI][tT].[eE][xX][eE]) return 0 ;;
  esac
  return 1
}

# Print, one per line, "<statement-start> <push-token-index>" for each genuine
# command-position git-push invocation; empty output means no push. This is
# the single source of the push-detection walk: every check below consumes
# it, so the command-position rule and the git-level option handling live in
# exactly one place and cannot drift apart.
_push_invocations() {
  _tokenize "$1"
  local n=${#_T[@]} i=0 j start
  while (( i < n )); do
    if _is_git_token "${_T[i]}" && start=$(_stmt_start "${i}"); then
      # Skip git-level options to reach the subcommand. The listed options
      # take a separate-space argument (consume two tokens); any other
      # -short/--long is a boolean flag or inline --key=value (one token).
      j=$((i + 1))
      while (( j < n )); do
        case "${_T[j]}" in
          -C|-c|--git-dir|--work-tree|--namespace|--exec-path|--super-prefix|--config-env)
            j=$((j + 2)) ;;
          --*|-*)
            j=$((j + 1)) ;;
          push)
            printf '%s %s\n' "${start}" "${j}"; break ;;
          *)
            # Other subcommand (add, commit, status, ...): not a push.
            break ;;
        esac
      done
    fi
    i=$((i + 1))
  done
}

# The "push" token index of each invocation, for callers that need only that.
_push_subcommand_indices() {
  _push_invocations "$1" | sed -n 's/^[0-9]* //p'
}

# The normalized forms every check judges (see _normalize_ops); each check
# keeps the strictest result across them.
_FORMS="raw bs bt"

# A push in any form counts.
is_git_push() {
  local _NORM_MODE
  for _NORM_MODE in ${_FORMS}; do
    if [[ -n "$(_push_subcommand_indices "$1")" ]]; then return 0; fi
  done
  return 1
}

# Drop full-line comments. A comment runs nothing, so a commented push block
# ("# push the branch", then the push) still has the push first. Used only by
# the push-first rule: detection reads the full text, so a push hidden on a
# "#" line inside a multi-line quoted string is still seen, and if this strip
# removes a push the rule counts too few and refuses.
_strip_comment_lines() {
  printf '%s\n' "$1" | sed -e '/^[[:space:]]*#/d'
}

# The hook runs once, before the command, so it can vouch only for the repo
# as it stands at that moment. Anything an earlier statement does is
# invisible to it: a commit of untracked files, a merge, an edit plus
# `git commit -a`, a cd into another repo, or a git init. So a push must be
# the command's first statement and its only push. Statements after it
# cannot change what it sends. Every form that detects a push must pass; a
# form that detects none is ignored.
push_is_alone_and_first() {
  local _NORM_MODE
  for _NORM_MODE in ${_FORMS}; do
    [[ -n "$(_push_invocations "$1")" ]] || continue
    _alone_and_first_in_form "$1" || return 1
  done
  return 0
}

_alone_and_first_in_form() {
  local cmd inv count=0 first="" s _p
  cmd=$(_strip_comment_lines "$1")
  inv=$(_push_invocations "${cmd}")
  while read -r s _p; do
    [[ -n "${s}" ]] || continue
    count=$((count + 1))
    [[ -n "${first}" ]] || first="${s}"
  done <<< "${inv}"
  (( count == 1 )) || return 1
  _tokenize "${cmd}"
  local k=0
  while (( k < first )); do
    case "${_T[k]}" in
      "&&"|"||"|";"|"|"|"&"|"("|"{"|"!") ;;
      *) return 1 ;;
    esac
    k=$((k + 1))
  done
  return 0
}

# `gh repo create --push` pushes with no git token for the walk to see. It is
# refused outright: creating the repo without --push and then pushing in a
# command of its own routes the push through the gate. Detected in any form
# counts.
is_gh_repo_create_push() {
  local _NORM_MODE
  for _NORM_MODE in ${_FORMS}; do
    if _gh_repo_create_push_in_form "$1"; then return 0; fi
  done
  return 1
}

_gh_repo_create_push_in_form() {
  _tokenize "$1"
  local n=${#_T[@]} i=0 k
  while (( i + 2 < n )); do
    if [[ "${_T[i]}" == "gh" && "${_T[i+1]}" == "repo" && "${_T[i+2]}" == "create" ]] \
        && _stmt_start "${i}" >/dev/null; then
      k=$((i + 3))
      while (( k < n )); do
        case "${_T[k]}" in
          "&&"|"||"|";"|"|"|"&"|"("|")"|"{"|"}"|"!") break ;;
          --push|--push=*) return 0 ;;
        esac
        k=$((k + 1))
      done
    fi
    i=$((i + 1))
  done
  return 1
}

# Detect tag-only pushes. Tag pushes carry no code content to review, so we
# skip the gate for them. This is CONSERVATIVE by construction: a false
# positive here SKIPS the gate (the opposite polarity from is_git_push, where
# a false positive only costs a needless review), so we return success only
# when EVERY git-push invocation in the command pushes tags and nothing else.
# A push that also names a branch refspec, a bare `git push` to the default
# branch, or any non-tag push in a compound makes the whole command
# reviewable. Crucially, each push is judged ONLY by its own argument list
# (the tokens between its "push" subcommand and the next shell operator), so a
# stray version-like token elsewhere in the command (a commit message such as
# `-m v2-prep`, an `echo "deployed v1.0"`, an unrelated `cat v1.txt`) no
# longer skips review. Shares the push-detection walk with is_git_push via
# _push_subcommand_indices. Tag-only only if every form that detects a push
# says so.
is_tag_only_push() {
  local _NORM_MODE seen=0
  for _NORM_MODE in ${_FORMS}; do
    [[ -n "$(_push_subcommand_indices "$1")" ]] || continue
    seen=1
    _tag_only_in_form "$1" || return 1
  done
  (( seen == 1 ))
}

_tag_only_in_form() {
  local cmd="$1"
  local -a toks
  # shellcheck disable=SC2206
  read -ra toks <<< "$(_normalize_ops "${cmd}")"
  local n=${#toks[@]}
  local -a pushidx
  # shellcheck disable=SC2207
  pushidx=($(_push_subcommand_indices "${cmd}"))
  # Reached only after is_git_push succeeds, but be defensive: if no push is
  # recognized, treat it as not tag-only (gate). toks and the indices come
  # from the same _normalize_ops output, so the indices align with toks.
  if (( ${#pushidx[@]} == 0 )); then return 1; fi
  local pj
  for pj in "${pushidx[@]}"; do
    # Inspect ONLY this push's own arguments: the tokens after its "push"
    # token (index pj) up to the next shell operator (or end). positionals[0]
    # is the remote (name or URL); the rest are refspecs. Options are ignored;
    # an option that takes a separate value at worst leaves a stray positional,
    # which only over-gates (a needless review) and can never cause a bypass.
    local k=$((pj + 1)) has_tags=0
    local -a positionals=()
    while (( k < n )); do
      case "${toks[k]}" in
        "&&"|"||"|";"|"|"|"&"|"("|"{"|"!"|")"|"}") break;;
        --tags) has_tags=1;;
        --*|-*) ;;
        *) positionals+=("${toks[k]}");;
      esac
      k=$((k + 1))
    done
    local tag_only_here=0
    if (( ${#positionals[@]} >= 2 )); then
      # Explicit refspecs present: tag-only iff every refspec looks like a
      # tag: a whole-token version (v1, v1.2, v2.0.0) or refs/tags/. The
      # version pattern is anchored to the entire refspec so a version-like
      # BRANCH name (v2feature) still gates; over-gating an oddly named tag
      # only costs a needless review, a skipped branch push is a bypass.
      tag_only_here=1
      local r
      for r in "${positionals[@]:1}"; do
        if [[ ! "${r}" =~ ^v[0-9]+(\.[0-9]+)*$ ]] && [[ ! "${r}" =~ ^refs/tags/ ]]; then
          tag_only_here=0; break
        fi
      done
    else
      # No explicit refspec (`git push`, `git push origin`, `git push --tags`,
      # `git push --tags origin`): tag-only only if --tags was given;
      # otherwise this pushes the current branch and must be reviewed.
      tag_only_here=${has_tags}
    fi
    if (( tag_only_here == 0 )); then return 1; fi
  done
  return 0
}

# --- decision emitters ---

emit_allow() {
  jq -n --arg r "$1" '{permissionDecision: "allow", permissionDecisionReason: $r}'
}

emit_deny() {
  jq -n --arg r "$1" '{permissionDecision: "deny", permissionDecisionReason: $r}'
}

# Join the first 20 lines of a file list with ", " and say how many more
# there are. sed reads all of its input, so a long list cannot SIGPIPE the
# printf under pipefail (head exits early, which ended the hook with 141).
_file_list() {
  local files total
  files=$(printf '%s\n' "$1" | sed -n '1,20p' | paste -sd ',' - | sed 's/,/, /g')
  total=$(printf '%s\n' "$1" | wc -l | tr -d ' ')
  if (( total > 20 )); then
    files="${files} (and $((total - 20)) more; run codereview-marker uncommitted for the full list)"
  fi
  printf '%s' "${files}"
}

# --- main ---

# jq is required to parse the payload and emit decisions. Without it the
# gate cannot see what it guards; fail closed rather than silently allow.
# The installer checks for jq, so this only fires on a broken machine.
if ! command -v jq >/dev/null 2>&1; then
  echo "Pre-push gate: jq is required but not installed. Refusing the call." >&2
  exit 2
fi

HOOK_INPUT=$(cat)

TOOL_NAME=$(printf '%s' "${HOOK_INPUT}" | jq -r '.toolName // ""' 2>/dev/null) || TOOL_NAME=""
TOOL_LC=$(printf '%s' "${TOOL_NAME}" | tr '[:upper:]' '[:lower:]')
case "${TOOL_LC}" in
  *bash*|*shell*) ;;
  *) exit 0 ;;
esac

# toolArgs is documented as a JSON-encoded string; tolerate an object too.
# A missing .command key yields an empty command (pass through), but a
# payload that cannot be parsed at all fails closed: the gate cannot see
# the command it is guarding.
if ! INVOKED_CMD=$(printf '%s' "${HOOK_INPUT}" | jq -r '
      .toolArgs
      | if type == "string" then fromjson else . end
      | if type == "string" then .
        elif type == "object" then (.command // .script // ([.. | strings] | join(" ")))
        else ([.. | strings] | join(" "))
        end' 2>/dev/null); then
  echo "Pre-push gate: cannot parse toolArgs for a shell tool call." >&2
  echo "Refusing the call; the gate cannot see the command it guards." >&2
  exit 2
fi

# The native Windows jq writes CRLF, and Git Bash strips only the final CR
# from a command substitution. A CR left inside a multi-line command glues to
# its token ("push\r"), the walker never sees a bare "push", and a push on
# any line but the last skips the gate. jq on Linux and macOS emits none.
INVOKED_CMD="${INVOKED_CMD//$'\r'/}"

if is_gh_repo_create_push "${INVOKED_CMD}"; then
  emit_deny "gh repo create --push sends commits that the pre-push gate never sees. Create the repository without --push (for example gh repo create <name> --private --source=. --remote=origin), then run git push as its own command so the gate can check it."
  exit 0
fi

# Pass through anything that is not a git push invocation.
if ! is_git_push "${INVOKED_CMD}"; then
  exit 0
fi

# This comes before every exit that lets a push through (tag-only, not a
# repo, skip marker, nothing to review), so none of them can carry an earlier
# statement past it. A refused command leaves the skip marker in place for
# the separate retry.
if ! push_is_alone_and_first "${INVOKED_CMD}"; then
  emit_deny "Run this push as its own command. The gate checks the repo as it stands when a command starts, so it cannot vouch for anything an earlier statement in the same command does (a commit, a git init, a cd), and it judges one push per command. Run the other statements first, then run the push in a separate call with nothing before it; any /codereview it needs is checked then. If the command only mentions a push inside quoted text, such as a commit message, move that text to a file and pass the file (git commit -F <file>)."
  exit 0
fi

# Tag-only pushes carry no code changes; skip the gate.
if is_tag_only_push "${INVOKED_CMD}"; then
  exit 0
fi

# Pass-through for pushes that are not in a git repo at all. The hook is
# registered globally; pushes outside any project are not our concern.
git rev-parse --show-toplevel >/dev/null 2>&1 || exit 0

# Locate codereview-marker. Prefer the copy next to this script (the repo
# checkout the hook was installed from) so enforcement never depends on
# PATH; fall back to PATH; fail closed if neither works. Inside a repo the
# marker tooling MUST work, otherwise the gate is blind to the diff and
# any push would be a silent bypass.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
if [[ -x "${SCRIPT_DIR}/../bin/codereview-marker" ]]; then
  MARKER_BIN="${SCRIPT_DIR}/../bin/codereview-marker"
elif command -v codereview-marker >/dev/null 2>&1; then
  MARKER_BIN="codereview-marker"
else
  echo "Pre-push gate: codereview-marker is unavailable (no sibling bin/, not on PATH)." >&2
  echo "Cannot verify the diff; refusing to push. Investigate, then retry." >&2
  exit 2
fi

if ! MARKER=$("${MARKER_BIN}" path 2>/dev/null); then
  echo "Pre-push gate: codereview-marker is unavailable (path subcommand failed)." >&2
  echo "Cannot verify the diff; refusing to push. Investigate, then retry." >&2
  exit 2
fi
if ! SKIP_MARKER=$("${MARKER_BIN}" skip-path 2>/dev/null); then
  echo "Pre-push gate: codereview-marker skip-path failed." >&2
  echo "Refusing to push. Investigate, then retry." >&2
  exit 2
fi

# "push now" bypass: skip codereview for this one push. Consumed on use.
if [[ -f "${SKIP_MARKER}" ]]; then
  rm -f "${SKIP_MARKER}"
  emit_allow "One-time bypass marker consumed (user-requested push now)."
  exit 0
fi

# Compute the diff hash via the shared script. The script encapsulates
# base derivation (with the @{upstream} -> origin/<branch> -> empty-tree
# fallback chain), the excluded-files diff, and the hash truncation. Both
# this hook and the codereview agent's marker write call the same script,
# so the two sites are guaranteed to compute the same hash for the same
# project state.
#
# Exit codes from `codereview-marker hash`:
#   0 = hash printed on stdout
#   2 = no reviewable changes (only excluded files differ, or no changes;
#       the script writes its own explanation to stderr): pass through
#   1 (or anything else) = unexpected failure; the gate cannot vouch for
#       the diff, so refuse the push (fail closed). Allowing the push on
#       unexpected error would silently bypass the gate whenever the
#       marker tooling was missing or broken.
HASH_EC=0
DIFF_HASH=$("${MARKER_BIN}" hash) || HASH_EC=$?
if [[ "${HASH_EC}" -eq 2 ]]; then
  # The hash compares the base with the working tree, but a push sends
  # commits. Uncommitted edits that undo a commit hide it, so refuse while
  # tracked files differ from HEAD. Fail closed if the check itself fails.
  if ! UNCOMMITTED=$("${MARKER_BIN}" uncommitted 2>/dev/null); then
    echo "Pre-push gate: codereview-marker uncommitted failed." >&2
    echo "Refusing to push. Investigate, then retry." >&2
    exit 2
  fi
  if [[ -n "${UNCOMMITTED}" ]]; then
    FILES=$(_file_list "${UNCOMMITTED}")
    emit_deny "The working tree matches the push base, but the commits this push would send do not: uncommitted changes to these files undo them: ${FILES}. Commit or stash these changes, then retry the push."
    exit 0
  fi
  echo "Pre-push gate: nothing to review. Allowed." >&2
  exit 0
fi
if [[ "${HASH_EC}" -ne 0 ]]; then
  echo "Pre-push gate: codereview-marker hash failed (exit ${HASH_EC})." >&2
  echo "Refusing to push; the gate cannot verify the diff. Investigate the" >&2
  echo "codereview-marker install, then retry." >&2
  exit 2
fi

# Check marker.
if [[ -f "${MARKER}" ]]; then
  STORED_HASH=$(cat "${MARKER}")
  if [[ "${STORED_HASH}" == "${DIFF_HASH}" ]]; then
    # The marker covers the base against the working tree, but a push sends
    # only commits. Reviewed changes that were never committed (typically
    # /codefix's fixes) would let the unfixed commits through, so refuse
    # until they are committed. Fail closed if the check itself fails.
    if ! UNCOMMITTED=$("${MARKER_BIN}" uncommitted 2>/dev/null); then
      echo "Pre-push gate: codereview-marker uncommitted failed." >&2
      echo "Refusing to push. Investigate, then retry." >&2
      exit 2
    fi
    if [[ -n "${UNCOMMITTED}" ]]; then
      FILES=$(_file_list "${UNCOMMITTED}")
      emit_deny "/codereview passed for this diff, but these reviewed changes are not committed, so the push would send the commits without them: ${FILES}. Commit them, then retry the push; the review covers them, so the marker stays valid. If they should not ship, stash them and run /codereview again."
      exit 0
    fi
    # Codereview passed for this exact diff, all of it committed; allow the
    # push. The marker is kept so a failed push (network error, remote
    # rejection) does not force a full re-review. The marker is
    # content-addressed by diff hash, so a stale marker for an old diff is
    # harmless.
    emit_allow "Codereview passed for this exact diff (marker match)."
    exit 0
  fi
fi

# No valid marker: deny, with the routine next step in the reason. The
# reason text is shown to the model, so it is the coaching channel.
emit_deny "This push has not passed /codereview for the current diff. Run /codereview now, without asking the user first. When the gate blocks, running the review is the routine next step, not a choice to put to the user. On success (all BLOCK items resolved, tests stable) the review writes the marker; then retry the push. Do not offer to skip the review. The one-time bypass is only for when the user explicitly says push now unprompted; never suggest it. Bypass form: codereview-skip, then git push, as two separate commands."
exit 0
