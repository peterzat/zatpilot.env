#!/usr/bin/env bash
set -euo pipefail

# Remove this repo's wiring from the live system: the gate hook
# registration, global instructions, skills, agents, helper scripts and
# their shims, the PATH entries, the marker cache, and the git globals the
# installer added. The inverse of zatpilot.env-install.sh, and the only
# place removal is defined.
#
# Targets ${COPILOT_HOME:-~/.copilot}. Like the installer, this script
# never touches the CLI's own state or configuration files
# (settings.json, config.json, permissions-config.json).
#
# Two rules run through the whole script:
#
#   1. Remove only what this checkout installed. A target goes when it is a
#      symlink or junction into this repo, or a copy of a committed
#      version of the repo file (what the installer leaves on a Windows box
#      that cannot create symlinks). Anything else is reported and left
#      alone. The .bak the installer made of a pre-existing file is
#      restored, not deleted.
#   2. Reverse wiring, not preferences. Git identity, init.defaultBranch,
#      Git's own bin directory on the Windows PATH, and the CLI's
#      includeCoAuthoredBy setting are either the user's or shared with
#      other tools, and nothing records whether the installer set them or
#      found them that way. They are listed at the end with a pointer to
#      undo them rather than removed here.
#
# The gate registration comes off first: it is the one piece that changes
# CLI behavior, so an interrupted run never leaves a live gate pointing into
# a half-removed install.
#
# Run with --dry-run to print every mutation without performing one.

usage() {
  cat <<'USAGE'
Usage: zatpilot.env-uninstall.sh [--dry-run] [--help]

Removes the wiring installed by zatpilot.env-install.sh from
${COPILOT_HOME:-~/.copilot}, the shell rc file, and the git globals.

  -n, --dry-run   print every mutation without performing it
  -h, --help      show this message
USAGE
}

DRY=0
for arg in "$@"; do
  case "${arg}" in
    -n|--dry-run) DRY=1 ;;
    -h|--help)    usage; exit 0 ;;
    *)            echo "Unknown option: ${arg}"; echo; usage; exit 1 ;;
  esac
done

if [[ "${EUID}" -eq 0 ]]; then
  echo "Run this as your normal user, not root."
  exit 1
fi

# --- platform ---
case "$(uname -s)" in
  Darwin)               PLATFORM=macos ;;
  MINGW*|MSYS*|CYGWIN*) PLATFORM=windows ;;
  *)                    PLATFORM=linux ;;
esac

# jq is deliberately not required here. The installer needs it to write the
# hook registration, but an uninstall has to work on a machine where jq is
# already gone, so the one value read back out of that JSON uses sed.

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COPILOT_DIR="${COPILOT_HOME:-${HOME}/.copilot}"
BIN_DIR="${COPILOT_DIR}/bin"
HOOKS_JSON="${COPILOT_DIR}/hooks/zatpilot-env.json"
HOOK_SCRIPT="${REPO_DIR}/hooks/pre-push-codereview.sh"

# Everything found but not removed, so the closing summary can name it
# instead of leaving the user to re-read the log. The count is tracked
# separately: bash 3.2 under set -u treats an empty array as unset.
KEPT=()
KEPT_COUNT=0

keep() {
  echo "    KEPT $1"
  KEPT+=("$2")
  KEPT_COUNT=$((KEPT_COUNT + 1))
}

winpath() {
  if [[ "${PLATFORM}" == "windows" ]]; then
    cygpath -m "$1"
  else
    printf '%s' "$1"
  fi
}

# pathkey <path>: a comparable form of a path. On Windows the same location
# reaches this script in several spellings depending on which program
# produced it: MSYS POSIX, drive-letter with either slash, a mounted alias
# such as /tmp, and either case. Only a round trip through cygpath collapses
# those to one form, so the comparison is worth the two forks.
#
# The trailing slash is not cosmetic. MSYS reports a junction as a symlink,
# and when its target resolves through a mount alias readlink hands the path
# back with a slash appended that the installer never wrote. Unstripped, a
# junction install (the Windows fallback when the account cannot create
# symlinks) would classify as foreign and survive the uninstall untouched.
pathkey() {
  local p="$1"
  if [[ "${PLATFORM}" == "windows" ]]; then
    p="$(cygpath -u "$(cygpath -m "${p}")" 2>/dev/null || printf '%s' "${p}")"
    p="$(printf '%s' "${p}" | tr 'A-Z' 'a-z')"
  fi
  while [[ "${p}" == */ && "${p}" != "/" ]]; do
    p="${p%/}"
  done
  printf '%s' "${p}"
}

# run <command...>: the single place a mutation happens. Under --dry-run the
# command is printed and not executed, which is why every removal below goes
# through it rather than calling rm, mv, or git directly.
run() {
  if [[ "${DRY}" -eq 1 ]]; then
    printf '    [dry-run]'
    printf ' %q' "$@"
    printf '\n'
    return 0
  fi
  "$@"
}

# did <past-tense message>: the report that pairs with a run. Silent under
# --dry-run, where run has already printed the command and nothing has
# happened to report.
did() {
  [[ "${DRY}" -eq 1 ]] || printf '    %s\n' "$1"
}

# Paths this run removes (or, under --dry-run, would remove), newline-framed,
# so the .bak restore and directory pruning can report what a real run does.
REMOVED=$'\n'
removed_by_run() { [[ "${REMOVED}" == *$'\n'"$1"$'\n'* ]]; }

# is_repo_copy <file> <src>: true when the file is a byte-identical copy of
# the repo source or of any committed version of it. The installer uses the
# same test: a pull leaves a copy-mode install behind the repo, and judged
# against the current file alone every stale copy would read as foreign and
# outlive the uninstall. The history is captured before matching: under
# pipefail, grep -q closing the pipe early would turn a match into a
# failure.
is_repo_copy() {
  local p="$1" src="$2" blob history
  cmp -s "${p}" "${src}" && return 0
  blob=$(git -C "${REPO_DIR}" hash-object --no-filters -- "${p}" 2>/dev/null) || return 1
  history=$(git -C "${REPO_DIR}" log --all --format= --raw --no-abbrev \
    -- "${src#"${REPO_DIR}/"}" 2>/dev/null) || return 1
  [[ -n "${blob}" && "${history}" == *" ${blob} "* ]]
}

# classify <path> [source]: prints ours, foreign, or absent. "ours" means
# the installer put it there from this checkout: a symlink or junction whose
# target is the repo source, or (copy mode) a copy of a committed version
# of it.
classify() {
  local p="$1" src="${2:-}" target

  if [[ ! -e "${p}" && ! -L "${p}" ]]; then
    printf 'absent'
    return
  fi

  if [[ -L "${p}" ]]; then
    target="$(readlink "${p}" 2>/dev/null || true)"
    if [[ -n "${src}" && "$(pathkey "${target}")" == "$(pathkey "${src}")" ]]; then
      printf 'ours'
    else
      printf 'foreign'
    fi
    return
  fi

  if [[ -d "${p}" ]]; then
    # A junction is a plain directory to MSYS and a reparse point to
    # Windows, so ask Windows what it points at.
    if [[ "${PLATFORM}" == "windows" ]]; then
      target=$(powershell.exe -NoProfile -Command \
        "(Get-Item -LiteralPath '$(winpath "${p}")' -Force).Target | Select-Object -First 1" \
        2>/dev/null | tr -d '\r')
      if [[ -n "${target}" && -n "${src}" && "$(pathkey "${target}")" == "$(pathkey "${src}")" ]]; then
        printf 'ours'
        return
      fi
    fi
    printf 'foreign'
    return
  fi

  if [[ -n "${src}" ]] && is_repo_copy "${p}" "${src}"; then
    printf 'ours'
  else
    printf 'foreign'
  fi
}

# remove_dir_link <path>: remove a directory link without following it. This
# is the one place a mistake would be unrecoverable: a junction is a
# populated directory as far as MSYS is concerned, so `rm -rf` here would
# walk into the checkout and delete the real skill files.
#
# rm removes the link itself for both a symlink and (on current MSYS, which
# reports junctions as symlinks) a junction. The PowerShell branch is the
# fallback for when a junction presents as a plain directory instead;
# RemoveDirectory on a reparse point drops the link alone, whatever the
# target holds, and the non-recursive form cannot do anything else.
remove_dir_link() {
  local p="$1"
  if [[ -L "${p}" ]]; then
    rm -f "${p}"
  else
    powershell.exe -NoProfile -Command \
      "[System.IO.Directory]::Delete('$(winpath "${p}")', \$false)" >/dev/null
  fi
}

# unlink_target <path> <source> <label>: the removal each section repeats.
unlink_target() {
  local p="$1" src="$2" label="$3"
  case "$(classify "${p}" "${src}")" in
    ours)
      if [[ -d "${p}" ]]; then
        run remove_dir_link "${p}"
      else
        run rm -f "${p}"
      fi
      REMOVED+="${p}"$'\n'
      did "removed ${label}"
      ;;
    foreign)
      keep "${label}: not installed from this checkout" "${p}"
      ;;
    absent)
      echo "    absent ${label}"
      ;;
  esac
}

# prune_empty_dir <path>: drop a directory the installer created, but only
# when nothing else moved in. Another tool's content keeps the directory.
prune_empty_dir() {
  local d="$1" entry left=0
  [[ -d "${d}" && ! -L "${d}" ]] || return 0
  # Under --dry-run nothing was removed, so a directory counts as empty when
  # every entry in it is one this run would have removed.
  for entry in "${d}"/.* "${d}"/*; do
    case "${entry##*/}" in .|..) continue ;; esac
    [[ -e "${entry}" || -L "${entry}" ]] || continue
    [[ "${DRY}" -eq 1 ]] && removed_by_run "${entry}" && continue
    left=1
  done
  if [[ "${left}" -eq 0 ]]; then
    run rmdir "${d}"
    did "removed empty ${d}"
  fi
}

echo "==> zatpilot.env-uninstall: removing repo wiring from the live system"
echo "    Repo:     ${REPO_DIR}"
echo "    Target:   ${COPILOT_DIR}"
echo "    Platform: ${PLATFORM}"
if [[ "${DRY}" -eq 1 ]]; then
  echo "    Mode:     dry run, nothing is changed"
fi
echo

# --- gate hook registration ---
echo "==> Removing ${HOOKS_JSON}"
if [[ -f "${HOOKS_JSON}" ]]; then
  # One value is read back: the registered script path, so a registration
  # left by a different checkout is named rather than removed in silence.
  REGISTERED=$(sed -n 's/.*"bash"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "${HOOKS_JSON}" | head -1)
  if [[ -n "${REGISTERED}" && "$(pathkey "${REGISTERED}")" != "$(pathkey "$(winpath "${HOOK_SCRIPT}")")" ]]; then
    echo "    WARNING: this registration points at ${REGISTERED},"
    echo "    not at this checkout. Removing it turns off that gate too."
  fi
  run rm -f "${HOOKS_JSON}"
  REMOVED+="${HOOKS_JSON}"$'\n'
  did "removed the gate registration"
else
  echo "    absent"
fi
prune_empty_dir "${COPILOT_DIR}/hooks"

# --- global instructions ---
INSTRUCTIONS_TARGET="${COPILOT_DIR}/copilot-instructions.md"
INSTRUCTIONS_SOURCE="${REPO_DIR}/copilot/global-copilot-instructions.md"
echo "==> Removing ${INSTRUCTIONS_TARGET}"
unlink_target "${INSTRUCTIONS_TARGET}" "${INSTRUCTIONS_SOURCE}" "copilot-instructions.md"

# The installer moves a pre-existing regular file aside rather than deleting
# it. Put it back, but only into the space our link just vacated.
if [[ -f "${INSTRUCTIONS_TARGET}.bak" ]]; then
  if { [[ ! -e "${INSTRUCTIONS_TARGET}" && ! -L "${INSTRUCTIONS_TARGET}" ]]; } \
     || removed_by_run "${INSTRUCTIONS_TARGET}"; then
    run mv "${INSTRUCTIONS_TARGET}.bak" "${INSTRUCTIONS_TARGET}"
    did "restored copilot-instructions.md from the installer's .bak"
  else
    keep "${INSTRUCTIONS_TARGET}.bak: the live file is not ours to replace" \
         "${INSTRUCTIONS_TARGET}.bak"
  fi
fi

# --- skills ---
echo "==> Removing skill links from ${COPILOT_DIR}/skills/"
for skill_dir in "${REPO_DIR}/copilot/skills"/*/; do
  skill_name="$(basename "${skill_dir}")"
  unlink_target "${COPILOT_DIR}/skills/${skill_name}" "${skill_dir%/}" "${skill_name}"
done
prune_empty_dir "${COPILOT_DIR}/skills"

# --- agents ---
echo "==> Removing agent links from ${COPILOT_DIR}/agents/"
for agent_file in "${REPO_DIR}/copilot/agents"/*.agent.md; do
  agent_name="$(basename "${agent_file}")"
  unlink_target "${COPILOT_DIR}/agents/${agent_name}" "${agent_file}" "${agent_name}"
done
prune_empty_dir "${COPILOT_DIR}/agents"

# --- helper scripts and their Windows shims ---
echo "==> Removing helper links from ${BIN_DIR}/"
for script in "${REPO_DIR}/bin"/*; do
  script_name="$(basename "${script}")"
  unlink_target "${BIN_DIR}/${script_name}" "${script}" "${script_name}"

  # The .cmd shim is generated, not linked, so it is identified by the repo
  # path it names rather than by being a link.
  shim="${BIN_DIR}/${script_name}.cmd"
  if [[ -f "${shim}" ]]; then
    if grep -qF "$(winpath "${script}")" "${shim}"; then
      run rm -f "${shim}"
      REMOVED+="${shim}"$'\n'
      did "removed ${script_name}.cmd"
    else
      keep "${script_name}.cmd: names a different checkout" "${shim}"
    fi
  fi
done
prune_empty_dir "${BIN_DIR}"

# --- PATH entry in the shell rc file ---
# The installer marks its line with a trailing `# zatpilot.env` comment.
# That marker, not the directory, identifies the line: an install made under
# a different COPILOT_HOME left the same kind of line and should also go.
if [[ "$(uname)" == "Darwin" ]]; then
  RC_FILE="${HOME}/.zshrc"
else
  RC_FILE="${HOME}/.bashrc"
fi

# Rewritten through cp so the rc file keeps its inode and mode. Trailing
# blank lines go with it: the installer prepends a newline to its entry, and
# an install/uninstall cycle would otherwise leave one behind every time.
remove_path_line() {
  local rc="$1" tmp
  tmp="$(mktemp)"
  awk '
    /^export PATH=/ && index($0, "# zatpilot.env") { next }
    /^[[:space:]]*$/ { pending = pending $0 "\n"; next }
    { printf "%s", pending; pending = ""; print }
  ' "${rc}" > "${tmp}"
  cp "${tmp}" "${rc}"
  rm -f "${tmp}"
}

echo "==> Removing the PATH entry from ${RC_FILE}"
if [[ -f "${RC_FILE}" ]] && grep -qE '^export PATH=.*# zatpilot\.env' "${RC_FILE}"; then
  run remove_path_line "${RC_FILE}"
  did "removed (open a new shell to drop it from the environment)"
else
  echo "    absent"
fi

# The installer creates .bash_profile on Windows only when no login-shell
# file existed, and only as the two-line bridge to .bashrc. Remove it when
# it is still exactly that; anything added since makes it the user's file.
BASH_PROFILE="${HOME}/.bash_profile"
if [[ "${PLATFORM}" == "windows" && -f "${BASH_PROFILE}" ]] \
   && grep -q "Created by zatpilot.env-install.sh" "${BASH_PROFILE}"; then
  echo "==> Removing ${BASH_PROFILE}"
  # The exact bytes zatpilot.env-install.sh writes; a line count would also
  # match an edited second line or a third line saved without a newline.
  if cmp -s "${BASH_PROFILE}" <(printf '%s\n' \
       '# Created by zatpilot.env-install.sh: login shells read this, not .bashrc.' \
       '[ -f ~/.bashrc ] && . ~/.bashrc'); then
    run rm -f "${BASH_PROFILE}"
    did "removed (it was the installer's .bashrc bridge)"
  else
    keep "${BASH_PROFILE}: created by the installer but edited since" "${BASH_PROFILE}"
  fi
fi

# --- Windows user PATH ---
# Only the shim directory is removed. Git's bin directory is shared with
# every other program that needs git or bash on the PATH, and nothing
# records whether the installer added that entry or found it already there,
# so it stays and is reported at the end.
if [[ "${PLATFORM}" == "windows" && -z "${ZATPILOT_SKIP_WINDOWS_PATH:-}" ]]; then
  remove_windows_path_entry() {
    local entry="$1" result
    result=$(powershell.exe -NoProfile -Command "
      \$entry = '${entry}'
      \$current = [Environment]::GetEnvironmentVariable('Path','User')
      if (\$null -eq \$current) { \$current = '' }
      \$parts = \$current -split ';'
      if (\$parts -contains \$entry) {
        \$updated = (\$parts | Where-Object { \$_ -ne \$entry }) -join ';'
        [Environment]::SetEnvironmentVariable('Path', \$updated, 'User')
        'removed'
      } else { 'absent' }" 2>/dev/null | tr -d '\r')
    echo "    ${result:-failed}: ${entry}"
  }

  echo "==> Windows user PATH"
  run remove_windows_path_entry "$(cygpath -w "${BIN_DIR}")"
  echo "    (open a new terminal to pick this up)"
elif [[ "${PLATFORM}" == "windows" ]]; then
  # Set by tests/test-uninstall.sh, the same guard the installer honors, so
  # a sandboxed run cannot edit the real user PATH.
  echo "==> Windows user PATH: skipped (ZATPILOT_SKIP_WINDOWS_PATH is set)"
fi

# --- marker cache ---
# Markers record that a diff was reviewed. With the gate gone they mean
# nothing, and codereview-marker recreates the directory on demand.
CACHE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/copilot-codereview"
echo "==> Removing ${CACHE_DIR}"
if [[ -d "${CACHE_DIR}" ]]; then
  run rm -rf "${CACHE_DIR}"
  did "removed the marker cache"
else
  echo "    absent"
fi

# --- git globals ---
echo "==> Unwiring git globals"
EXCLUDES_FILE="$(winpath "${REPO_DIR}/gitconfig/ignore-global")"
ALIASES_INCLUDE="$(winpath "${REPO_DIR}/gitconfig/aliases.gitconfig")"

CURRENT_EXCLUDES="$(git config --global core.excludesfile 2>/dev/null || true)"
if [[ -z "${CURRENT_EXCLUDES}" ]]; then
  echo "    absent: core.excludesfile"
elif [[ "$(pathkey "${CURRENT_EXCLUDES}")" == "$(pathkey "${EXCLUDES_FILE}")" ]]; then
  run git config --global --unset core.excludesfile
  did "unset core.excludesfile"
else
  keep "core.excludesfile: points at ${CURRENT_EXCLUDES}" "core.excludesfile"
fi

# include.path is multi-valued and its position in the file decides what
# overrides what, so only the matching entries are unset, each by its exact
# stored value (regex-escaped, since --fixed-value needs git 2.30), and the
# user's other includes keep their place.
INCLUDES=()
while IFS= read -r line; do
  [[ -n "${line}" ]] && INCLUDES+=("${line}")
done < <(git config --global --get-all include.path 2>/dev/null || true)

KEEP_COUNT=0
FOUND_INCLUDE=0
UNSET_VALUES=$'\n'
for value in ${INCLUDES[@]+"${INCLUDES[@]}"}; do
  if [[ "$(pathkey "${value}")" == "$(pathkey "${ALIASES_INCLUDE}")" ]]; then
    FOUND_INCLUDE=1
    # --unset-all takes every copy of a value at once; a second pass would fail.
    [[ "${UNSET_VALUES}" == *$'\n'"${value}"$'\n'* ]] && continue
    UNSET_VALUES+="${value}"$'\n'
    run git config --global --unset-all include.path \
      "^$(printf '%s' "${value}" | sed 's/[][\\.*^$+?(){}|]/\\&/g')\$"
  else
    KEEP_COUNT=$((KEEP_COUNT + 1))
  fi
done

if [[ "${FOUND_INCLUDE}" -eq 1 ]]; then
  did "removed the aliases include.path (${KEEP_COUNT} other include(s) kept)"
else
  echo "    absent: aliases include.path"
fi

echo
echo "==> Done"
echo
echo "Left in place, deliberately:"
echo "  git user.name and user.email      your identity, not this repo's wiring"
echo "  init.defaultBranch main           a preference, shared with everything else"
if [[ "${PLATFORM}" == "windows" ]]; then
  echo "  Git's bin on the Windows PATH     shared with every tool that needs git or bash"
fi
echo "  includeCoAuthoredBy false         the CLI setting the installer turns off;"
echo "                                    undo with: copilot config --rm includeCoAuthoredBy"
echo "  this checkout                     delete the directory when you are done with it"
if [[ "${KEPT_COUNT}" -gt 0 ]]; then
  echo
  echo "Found but not removed (not installed from this checkout):"
  for k in ${KEPT[@]+"${KEPT[@]}"}; do
    echo "  ${k}"
  done
fi
echo
echo "Verify:"
# Same computed comment column as the installer: these lines interpolate
# absolute paths whose length varies by user, repo location, and platform,
# so a fixed column lines up only on the machine it was written on.
VERIFY_CMDS=(
  "ls -la ${COPILOT_DIR}/"
  "ls ${HOOKS_JSON}"
  "git config --global --get-all include.path"
  "git st"
)
VERIFY_NOTES=(
  "no links from this repo left"
  "no such file: the gate is off"
  "no aliases.gitconfig entry"
  "no longer an alias"
)
VERIFY_WIDTH=0
for cmd in "${VERIFY_CMDS[@]}"; do
  (( ${#cmd} > VERIFY_WIDTH )) && VERIFY_WIDTH=${#cmd}
done
for i in "${!VERIFY_CMDS[@]}"; do
  printf '  %-*s  # %s\n' "${VERIFY_WIDTH}" "${VERIFY_CMDS[i]}" "${VERIFY_NOTES[i]}"
done
echo
echo "To reinstall, run zatpilot.env-install.sh from this directory."
