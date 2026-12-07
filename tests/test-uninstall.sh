#!/usr/bin/env bash
set -uo pipefail

# Tests for zatpilot.env-uninstall.sh.
#
# Installs into a sandboxed HOME, uninstalls, and asserts the result: every
# link, shim, registration, PATH entry, and git global the installer made is
# gone, and nothing else is. The sandbox means the test never touches the
# real ~/.copilot or the user's git config.
#
# Three properties matter more than the removals themselves, so each has its
# own phase:
#   - The repo survives. On a Windows box without symlinks the installer
#     leaves junctions, which look like populated directories to MSYS; a
#     recursive delete would walk into the checkout and destroy it.
#   - Foreign content survives. A real directory or a link into somewhere
#     else is the user's, whatever name it sits under.
#   - --dry-run changes nothing at all.

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
INSTALLER="${REPO_DIR}/zatpilot.env-install.sh"
UNINSTALLER="${REPO_DIR}/zatpilot.env-uninstall.sh"

case "$(uname -s)" in
  Darwin)               PLATFORM=macos ;;
  MINGW*|MSYS*|CYGWIN*) PLATFORM=windows ;;
  *)                    PLATFORM=linux ;;
esac

FAILS=0
TOTAL=0
pass() { TOTAL=$((TOTAL + 1)); printf '  ok   %s\n' "$1"; }
fail() { TOTAL=$((TOTAL + 1)); FAILS=$((FAILS + 1)); printf '  FAIL %s\n' "$1"; }

# Mirror the installer's symlink probe: on a Windows box that cannot create
# symlinks the install is junctions and copies, and the foreign-link phase
# has to build its decoy the same way.
LINK_MODE=symlink
if [[ "${PLATFORM}" == "windows" ]]; then
  export MSYS=winsymlinks:nativestrict
  PROBE=$(mktemp -d)
  : > "${PROBE}/t"
  if ln -s "${PROBE}/t" "${PROBE}/l" 2>/dev/null && [[ -L "${PROBE}/l" ]]; then
    LINK_MODE=symlink
  else
    LINK_MODE=copy
  fi
  rm -rf "${PROBE}"
fi

# gone <path>: nothing is there, not even a dangling link.
gone() { [[ ! -e "$1" && ! -L "$1" ]]; }

if [[ "${PLATFORM}" == "macos" ]]; then
  RC_NAME=".zshrc"
else
  RC_NAME=".bashrc"
fi

# in_sandbox <home> <script> [args...]: run an installer or uninstaller with
# HOME, git config, and the Windows PATH write all confined to the sandbox.
in_sandbox() {
  local home="$1" script="$2"
  shift 2
  (
    export HOME="${home}"
    export GIT_CONFIG_GLOBAL="${home}/.gitconfig"
    export GIT_NAME="Test User"
    export GIT_EMAIL="test@test.invalid"
    export ZATPILOT_SKIP_WINDOWS_PATH=1
    unset COPILOT_HOME ZATPILOT_FORCE_COPY
    unset XDG_CACHE_HOME
    bash "${script}" "$@"
  ) >/dev/null 2>&1
}

# A stub copilot stands in for the CLI, as in test-install.sh: the installer
# sets includeCoAuthoredBy through it, and the real CLI would write
# settings.json into the sandbox. The log shows whether the uninstaller
# calls it at all.
STUB_BIN=$(mktemp -d)
cat > "${STUB_BIN}/copilot" <<'STUB'
#!/usr/bin/env bash
printf '%s|%s\n' "${COPILOT_HOME:-}" "$*" >> "${STUB_COPILOT_LOG}"
STUB
chmod +x "${STUB_BIN}/copilot"
export PATH="${STUB_BIN}:${PATH}"
export STUB_COPILOT_LOG="${STUB_BIN}/calls.log"

sandbox_git() {
  local home="$1"
  shift
  GIT_CONFIG_GLOBAL="${home}/.gitconfig" git config --global "$@" 2>/dev/null
}

# ============================================================
echo "==> Full removal after a clean install"
# ============================================================

SANDBOX=$(mktemp -d)
cleanup() { rm -rf "${SANDBOX}" "${STUB_BIN}"; }
trap cleanup EXIT

COPILOT_DIR="${SANDBOX}/.copilot"
RC_FILE="${SANDBOX}/${RC_NAME}"
CACHE_DIR="${SANDBOX}/.cache/copilot-codereview"

printf '# user rc content\nexport USER_VAR=1\n' > "${RC_FILE}"

# An include above a later section: its position decides what it overrides,
# so the uninstall must leave it where it is.
: > "${SANDBOX}/early.gitconfig"
printf '[include]\n\tpath = %s\n[zattest]\n\tbelow = 1\n' "${SANDBOX}/early.gitconfig" \
  > "${SANDBOX}/.gitconfig"

in_sandbox "${SANDBOX}" "${INSTALLER}"
if [[ -f "${COPILOT_DIR}/hooks/zatpilot-env.json" ]]; then
  pass "precondition: install wired the sandbox"
else
  fail "precondition: install did not wire the sandbox (later results are meaningless)"
fi
if [[ "${PLATFORM}" == "windows" ]]; then
  if [[ -f "${SANDBOX}/.bash_profile" ]]; then
    pass "precondition: install created the .bash_profile bridge"
  else
    fail "precondition: install did not create the .bash_profile bridge"
  fi
fi

# A second include the uninstaller must leave behind.
OTHER_INCLUDE="${SANDBOX}/other.gitconfig"
: > "${OTHER_INCLUDE}"
sandbox_git "${SANDBOX}" --add include.path "${OTHER_INCLUDE}"

# A marker in the cache, so the removal is of a populated directory.
mkdir -p "${CACHE_DIR}"
: > "${CACHE_DIR}/some-marker"

calls_before=$(wc -l < "${STUB_COPILOT_LOG}" 2>/dev/null || echo 0)
in_sandbox "${SANDBOX}" "${UNINSTALLER}" ; ec=$?
if [[ "${ec}" -eq 0 ]]; then pass "uninstaller exits 0"; else fail "uninstaller exited ${ec}"; fi

# includeCoAuthoredBy may have been false before the install, and nothing
# records whether it was, so the uninstaller leaves it to the user.
calls_after=$(wc -l < "${STUB_COPILOT_LOG}" 2>/dev/null || echo 0)
if [[ "${calls_after}" -eq "${calls_before}" ]]; then
  pass "uninstaller does not change CLI settings"
else
  fail "uninstaller called copilot: $(tail -1 "${STUB_COPILOT_LOG}")"
fi

if gone "${COPILOT_DIR}/hooks/zatpilot-env.json"; then
  pass "gate registration removed"
else
  fail "gate registration still present"
fi

if gone "${COPILOT_DIR}/copilot-instructions.md"; then
  pass "instructions link removed"
else
  fail "instructions link still present"
fi

left=0
for s in spec pr codereview security tester architect; do
  gone "${COPILOT_DIR}/skills/${s}" || left=$((left + 1))
done
if [[ "${left}" -eq 0 ]]; then pass "six skill links removed"; else fail "${left} skill links remain"; fi

left=0
for a in codereview codefix security tester architect; do
  gone "${COPILOT_DIR}/agents/${a}.agent.md" || left=$((left + 1))
done
if [[ "${left}" -eq 0 ]]; then pass "five agent links removed"; else fail "${left} agent links remain"; fi

left=0
for b in codereview-marker codereview-skip spec-backlog-apply; do
  gone "${COPILOT_DIR}/bin/${b}" || left=$((left + 1))
done
if [[ "${left}" -eq 0 ]]; then pass "three helper links removed"; else fail "${left} helper links remain"; fi

if [[ "${PLATFORM}" == "windows" ]]; then
  left=0
  for b in codereview-marker codereview-skip spec-backlog-apply; do
    gone "${COPILOT_DIR}/bin/${b}.cmd" || left=$((left + 1))
  done
  if [[ "${left}" -eq 0 ]]; then pass "three .cmd shims removed"; else fail "${left} shims remain"; fi
fi

pruned=0
for d in skills agents bin hooks; do
  gone "${COPILOT_DIR}/${d}" && pruned=$((pruned + 1))
done
if [[ "${pruned}" -eq 4 ]]; then pass "emptied directories pruned"; else fail "only ${pruned} of 4 empty directories pruned"; fi

if gone "${CACHE_DIR}"; then pass "marker cache removed"; else fail "marker cache still present"; fi

# The repo is the thing a recursive delete through a junction would destroy.
intact=1
for f in copilot/skills/spec/SKILL.md copilot/agents/codereview.agent.md \
         bin/codereview-marker copilot/global-copilot-instructions.md; do
  [[ -f "${REPO_DIR}/${f}" ]] || intact=0
done
if [[ "${intact}" -eq 1 ]]; then pass "repo files survived the removal"; else fail "the uninstall deleted repo files"; fi

if grep -q 'zatpilot\.env' "${RC_FILE}" 2>/dev/null; then
  fail "PATH entry still in ${RC_NAME}"
else
  pass "PATH entry removed from ${RC_NAME}"
fi
if grep -q 'USER_VAR' "${RC_FILE}" 2>/dev/null; then
  pass "pre-existing rc content preserved"
else
  fail "pre-existing rc content lost"
fi
if [[ -n "$(tail -1 "${RC_FILE}")" ]]; then
  pass "no trailing blank line left in ${RC_NAME}"
else
  fail "trailing blank line left in ${RC_NAME}"
fi

exc=$(sandbox_git "${SANDBOX}" core.excludesfile)
if [[ -z "${exc}" ]]; then pass "core.excludesfile unset"; else fail "core.excludesfile still ${exc}"; fi

inc_all=$(sandbox_git "${SANDBOX}" --get-all include.path)
if ! printf '%s\n' "${inc_all}" | grep -qF "aliases.gitconfig"; then
  pass "aliases include.path removed"
else
  fail "aliases include.path still present"
fi
if printf '%s\n' "${inc_all}" | grep -qF "other.gitconfig"; then
  pass "unrelated include.path preserved"
else
  fail "unrelated include.path was dropped"
fi
inc_line=$(grep -n 'early\.gitconfig' "${SANDBOX}/.gitconfig" | head -1 | cut -d: -f1)
sec_line=$(grep -n '^\[zattest\]' "${SANDBOX}/.gitconfig" | head -1 | cut -d: -f1)
if [[ -n "${inc_line}" && -n "${sec_line}" && "${inc_line}" -lt "${sec_line}" ]]; then
  pass "unrelated include keeps its position above a later section"
else
  fail "unrelated include moved or vanished (include line ${inc_line:-none}, section line ${sec_line:-none})"
fi

if [[ "${PLATFORM}" == "windows" ]]; then
  if gone "${SANDBOX}/.bash_profile"; then
    pass ".bash_profile bridge removed"
  else
    fail ".bash_profile bridge still present"
  fi
fi

name=$(sandbox_git "${SANDBOX}" user.name)
if [[ "${name}" == "Test User" ]]; then pass "git identity left alone"; else fail "git identity changed: ${name}"; fi
branch=$(sandbox_git "${SANDBOX}" init.defaultBranch)
if [[ "${branch}" == "main" ]]; then pass "init.defaultBranch left alone"; else fail "init.defaultBranch changed: ${branch}"; fi

# ============================================================
echo ""
echo "==> Second run is idempotent"
# ============================================================

in_sandbox "${SANDBOX}" "${UNINSTALLER}" ; ec=$?
if [[ "${ec}" -eq 0 ]]; then pass "re-run on a clean system exits 0"; else fail "re-run exited ${ec}"; fi

# A run with nothing installed at all must also be quiet and successful.
EMPTY=$(mktemp -d)
in_sandbox "${EMPTY}" "${UNINSTALLER}" ; ec=$?
if [[ "${ec}" -eq 0 ]]; then pass "run against a never-installed HOME exits 0"; else fail "never-installed run exited ${ec}"; fi
if gone "${EMPTY}/.copilot"; then pass "never-installed HOME gains nothing"; else fail "uninstall created ${EMPTY}/.copilot"; fi

# A bridge the user extended is theirs, even when the added line has no
# final newline (Notepad's default) and the file still counts two newlines.
if [[ "${PLATFORM}" == "windows" ]]; then
  printf '%s\n%s\n%s' '# Created by zatpilot.env-install.sh: login shells read this, not .bashrc.' \
    '[ -f ~/.bashrc ] && . ~/.bashrc' 'export EDITOR=vim' > "${EMPTY}/.bash_profile"
  in_sandbox "${EMPTY}" "${UNINSTALLER}"
  if [[ -f "${EMPTY}/.bash_profile" ]]; then
    pass "edited .bash_profile bridge kept"
  else
    fail "edited .bash_profile bridge was removed"
  fi
fi
rm -rf "${EMPTY}"

# ============================================================
echo ""
echo "==> --dry-run changes nothing"
# ============================================================

DRY_HOME=$(mktemp -d)
# A pre-existing instructions file, so the install leaves a .bak that a real
# run would restore.
mkdir -p "${DRY_HOME}/.copilot"
echo "user content" > "${DRY_HOME}/.copilot/copilot-instructions.md"
in_sandbox "${DRY_HOME}" "${INSTALLER}"
in_sandbox "${DRY_HOME}" "${UNINSTALLER}" --dry-run ; ec=$?
if [[ "${ec}" -eq 0 ]]; then pass "dry run exits 0"; else fail "dry run exited ${ec}"; fi

kept=0
[[ -f "${DRY_HOME}/.copilot/hooks/zatpilot-env.json" ]] && kept=$((kept + 1))
[[ -e "${DRY_HOME}/.copilot/copilot-instructions.md" ]] && kept=$((kept + 1))
[[ -e "${DRY_HOME}/.copilot/skills/spec" ]] && kept=$((kept + 1))
[[ -e "${DRY_HOME}/.copilot/bin/codereview-marker" ]] && kept=$((kept + 1))
grep -q 'zatpilot\.env' "${DRY_HOME}/${RC_NAME}" 2>/dev/null && kept=$((kept + 1))
sandbox_git "${DRY_HOME}" --get-all include.path | grep -qF "aliases.gitconfig" && kept=$((kept + 1))
if [[ "${kept}" -eq 6 ]]; then pass "dry run left all six wiring points in place"; else fail "dry run removed something (${kept} of 6 intact)"; fi

# It has to print what it would do, or it is indistinguishable from a no-op.
dry_output=$(
  export HOME="${DRY_HOME}"
  export GIT_CONFIG_GLOBAL="${DRY_HOME}/.gitconfig"
  export ZATPILOT_SKIP_WINDOWS_PATH=1
  unset COPILOT_HOME
  unset XDG_CACHE_HOME
  bash "${UNINSTALLER}" --dry-run 2>&1
)
if printf '%s' "${dry_output}" | grep -q 'dry-run'; then
  pass "dry run reports the mutations it skipped"
else
  fail "dry run printed no mutation lines"
fi
if printf '%s' "${dry_output}" | grep -qF 'copilot config --rm includeCoAuthoredBy'; then
  pass "summary names the command that undoes the trailer setting"
else
  fail "summary does not say how to undo includeCoAuthoredBy"
fi
if printf '%s' "${dry_output}" | grep -q '\[dry-run\] mv .*copilot-instructions\.md\.bak' \
   && ! printf '%s' "${dry_output}" | grep -qF 'copilot-instructions.md.bak: the live file'; then
  pass "dry run reports the .bak restore a real run performs"
else
  fail "dry run does not report the .bak restore, or lists the .bak as kept"
fi
if printf '%s' "${dry_output}" | grep -q '\[dry-run\] rmdir .*/skills'; then
  pass "dry run reports the directories a real run prunes"
else
  fail "dry run does not report pruning the emptied directories"
fi
rm -rf "${DRY_HOME}"

# ============================================================
echo ""
echo "==> Foreign content is preserved"
# ============================================================

S3=$(mktemp -d)
mkdir -p "${S3}/.copilot/skills/spec"
echo "user content" > "${S3}/.copilot/copilot-instructions.md"
echo "user skill" > "${S3}/.copilot/skills/spec/SKILL.md"

in_sandbox "${S3}" "${INSTALLER}"

# After the install, point one skill name somewhere else, the way a user who
# maintains their own copy would. The uninstaller must not follow the name.
DECOY="${S3}/decoy-pr"
mkdir -p "${DECOY}"
echo "decoy skill" > "${DECOY}/SKILL.md"
rm -rf "${S3}/.copilot/skills/pr"
if [[ "${LINK_MODE}" == "symlink" ]]; then
  ln -s "${DECOY}" "${S3}/.copilot/skills/pr"
else
  powershell.exe -NoProfile -Command \
    "New-Item -ItemType Junction -Path '$(cygpath -m "${S3}/.copilot/skills/pr")' -Target '$(cygpath -m "${DECOY}")' -Force | Out-Null" \
    >/dev/null 2>&1
fi

# A generated shim naming a different checkout is also not ours to remove.
if [[ "${PLATFORM}" == "windows" ]]; then
  printf '@echo off\r\n"bash.exe" "C:/elsewhere/bin/codereview-marker" %%*\r\n' \
    > "${S3}/.copilot/bin/codereview-marker.cmd"
fi

in_sandbox "${S3}" "${UNINSTALLER}" ; ec=$?
if [[ "${ec}" -eq 0 ]]; then pass "uninstall over foreign content exits 0"; else fail "uninstall over foreign content exited ${ec}"; fi

if [[ -f "${S3}/.copilot/copilot-instructions.md" ]] \
   && [[ ! -L "${S3}/.copilot/copilot-instructions.md" ]] \
   && grep -q "user content" "${S3}/.copilot/copilot-instructions.md" \
   && gone "${S3}/.copilot/copilot-instructions.md.bak"; then
  pass "installer's .bak restored in place of the link"
else
  fail "the pre-existing instructions file was not restored"
fi

if [[ -f "${S3}/.copilot/skills/spec/SKILL.md" ]] && grep -q "user skill" "${S3}/.copilot/skills/spec/SKILL.md"; then
  pass "real skill directory preserved"
else
  fail "real skill directory was removed"
fi

if [[ -e "${S3}/.copilot/skills/pr" ]] && [[ -f "${DECOY}/SKILL.md" ]]; then
  pass "skill link into another location preserved"
else
  fail "a link this checkout did not install was removed"
fi

if [[ "${PLATFORM}" == "windows" ]]; then
  if [[ -f "${S3}/.copilot/bin/codereview-marker.cmd" ]]; then
    pass "shim naming another checkout preserved"
  else
    fail "a shim from another checkout was removed"
  fi
fi

rm -rf "${S3}"

# ============================================================
if [[ "${PLATFORM}" == "windows" ]]; then
echo ""
echo "==> Junction installs are removed, and only the junction"
# ============================================================
#
# A Windows account without Developer Mode gets junctions instead of
# symlinks, and this phase runs on any Windows box so the mode the developer
# is not using still gets tested. Two ways to fail: leave the junction (its
# target comes back in a spelling the comparison has to normalize first), or
# follow it and delete the checkout.

S4=$(mktemp -d)
in_sandbox "${S4}" "${INSTALLER}"

rm -rf "${S4}/.copilot/skills/spec"
powershell.exe -NoProfile -Command \
  "New-Item -ItemType Junction -Path '$(cygpath -m "${S4}/.copilot/skills/spec")' -Target '$(cygpath -m "${REPO_DIR}/copilot/skills/spec")' -Force | Out-Null" \
  >/dev/null 2>&1
if [[ -f "${S4}/.copilot/skills/spec/SKILL.md" ]]; then
  pass "precondition: junction install built"
else
  fail "precondition: could not build a junction install"
fi

in_sandbox "${S4}" "${UNINSTALLER}" ; ec=$?
if [[ "${ec}" -eq 0 ]]; then pass "uninstall over a junction exits 0"; else fail "uninstall over a junction exited ${ec}"; fi

if gone "${S4}/.copilot/skills/spec"; then
  pass "junction-installed skill removed"
else
  fail "junction-installed skill survived the uninstall"
fi
if [[ -f "${REPO_DIR}/copilot/skills/spec/SKILL.md" ]]; then
  pass "junction target (the checkout) untouched"
else
  fail "the uninstall deleted through the junction into the checkout"
fi

rm -rf "${S4}"

# ============================================================
echo ""
echo "==> Copy-mode installs are removed, stale copies included"
# ============================================================
#
# The installer's copy mode leaves junctions for skills and plain copies for
# files, and a pull leaves those copies behind the repo. A copy of an
# earlier committed version is still this checkout's own; judged against
# the current file alone it would read as foreign and outlive the uninstall.

S5=$(mktemp -d)
(
  export HOME="${S5}"
  export GIT_CONFIG_GLOBAL="${S5}/.gitconfig"
  export GIT_NAME="Test User"
  export GIT_EMAIL="test@test.invalid"
  export ZATPILOT_SKIP_WINDOWS_PATH=1
  export ZATPILOT_FORCE_COPY=1
  unset COPILOT_HOME XDG_CACHE_HOME
  bash "${INSTALLER}"
) >/dev/null 2>&1
if [[ -f "${S5}/.copilot/agents/codereview.agent.md" && ! -L "${S5}/.copilot/agents/codereview.agent.md" ]]; then
  pass "precondition: forced copy install made plain copies"
else
  fail "precondition: forced copy install did not make plain copies"
fi

# Stand in for a pull. A symlink here would mean copy mode was not honored,
# and writing through it would overwrite the tracked repo file.
rel=copilot/agents/codereview.agent.md
prev=$(git -C "${REPO_DIR}" log --format=%H -n 2 -- "${rel}" 2>/dev/null | sed -n 2p)
if [[ -n "${prev}" && ! -L "${S5}/.copilot/agents/codereview.agent.md" ]]; then
  git -C "${REPO_DIR}" show "${prev}:${rel}" > "${S5}/.copilot/agents/codereview.agent.md"
  in_sandbox "${S5}" "${UNINSTALLER}" ; ec=$?
  if [[ "${ec}" -eq 0 ]]; then pass "uninstall over a copy install exits 0"; else fail "uninstall over a copy install exited ${ec}"; fi
  if gone "${S5}/.copilot/agents/codereview.agent.md"; then
    pass "a stale agent copy is removed as this checkout's own"
  else
    fail "a stale agent copy was kept as foreign"
  fi
  left=0
  for s in spec pr codereview security tester architect; do
    gone "${S5}/.copilot/skills/${s}" || left=$((left + 1))
  done
  gone "${S5}/.copilot/copilot-instructions.md" || left=$((left + 1))
  if [[ "${left}" -eq 0 ]]; then pass "skill junctions and the instructions copy removed"; else fail "${left} copy-mode targets remain"; fi
  if [[ -f "${REPO_DIR}/copilot/skills/spec/SKILL.md" && -f "${REPO_DIR}/${rel}" ]]; then
    pass "repo files survived the copy-mode removal"
  else
    fail "the copy-mode removal deleted repo files"
  fi
else
  echo "  skip no earlier committed version to stand in for a pull (shallow clone)"
fi

rm -rf "${S5}"
fi

# ============================================================
echo ""
if [[ "${FAILS}" -eq 0 ]]; then
  echo "All ${TOTAL} checks passed."
else
  echo "${FAILS} of ${TOTAL} checks failed."
  exit 1
fi
