## Review - 2026-12-07 (commit: bc44c64)

**Summary:** Refresh review of origin/main..bc44c64: the installer turns off `includeCoAuthoredBy` through `copilot config`, the new uninstaller with its PowerShell launcher and suite, and the reopened SPEC criterion. The focus set is every changed file, so all of it was reviewed at full depth. The three commits are each one concern. Three WARNs in the uninstaller were auto-fixed in the working tree (uncommitted). Full suite on Windows 11 Git Bash: 932 of 932 checks across 6 suites before the fixes, 938 of 938 after (six new uninstall checks). /security scanned the seven surface files (0 BLOCK / 0 WARN / 16 NOTE), then re-checked the fixed files (0 BLOCK / 0 WARN / 15 NOTE, the include.path note resolved).

**External reviewers:**
None configured.

**Built-in review:**
`/code-review high`: 10 findings. 3 merged into the WARNs below, 1 folded into a WARN's fix (missing `.bash_profile` test), 6 kept as NOTEs.

### Findings

[WARN] zatpilot.env-uninstall.sh:459-463 - Removing the aliases include reordered the user's other includes. The uninstaller ran `git config --global --unset-all include.path` and re-added each kept value. Git drops the emptied `[include]` section and appends the re-added values at the end of ~/.gitconfig, so an include that sat above the user's own settings then overrode them, and an interrupted run lost them. Reproduced on git 2.55.0 in a sandbox config: the effective user.email flipped from the user's own value to the included one. High confidence. (also claude-code; also raised by /security) Fixed, see below.

[WARN] zatpilot.env-uninstall.sh:286-296, 243-252 - `--dry-run` misreported a real run. With the instructions link still present, the `.bak` check reported `KEPT ...copilot-instructions.md.bak: the live file is not ours to replace` and listed it as not installed from this checkout, where a real run restores it with `mv`. No `rmdir` of the emptied directories appeared either. README.md says `--dry-run` prints every change. High confidence. (also claude-code) Fixed, see below.

[WARN] zatpilot.env-uninstall.sh:371-379 - `.bash_profile` was deleted on a line count. A file with the installer's comment and two newline characters was removed even when the user had replaced the second line, or had added a third line without a final newline (Notepad's default). No test covered the removal, against AGENTS.md's install/uninstall symmetry rule. High confidence. (also claude-code; also raised by /security) Fixed, see below.

[NOTE] zatpilot.env-uninstall.sh:316, 324, 332 - The skills, agents, and bin loops walk only the names in the current checkout, so a link made for a name the repo has since renamed is left behind. 0ed95a7 renamed `bin/spec-backlog-apply.sh` to `bin/spec-backlog-apply`, so an install from before it, never re-run, keeps a `spec-backlog-apply.sh` link and `bin/` is not pruned. The installer has the same gap. Medium confidence it matters. (claude-code)

[NOTE] zatpilot.env-uninstall.sh:436-486 - The marker cache, the git globals, and the rc PATH line are machine-wide, so uninstalling a secondary COPILOT_HOME also clears the main install's review markers and unwires its git globals while its links and gate stay. The installer has the same machine-wide reach. Low confidence it matters. (claude-code)

[NOTE] zatpilot.env-uninstall.sh:72, 176 - Ownership compares a link's target to the logical `pwd`. An uninstall through a different spelling of the checkout path (a symlinked ~/src) classifies every link as foreign and keeps it, while the hook registration is still removed with a warning. This fails safe. (claude-code)

[NOTE] zatpilot.env-uninstall.sh:364-374 - When anything follows the installer's PATH line, the blank line the installer wrote before it survives, so repeated cycles add blank lines; the comment above the function says the cycle is clean. The awk also drops trailing blank lines the user wrote. (claude-code)

[NOTE] zatpilot.env-uninstall.sh:387-401 - On Windows, an install into a HOME with no rc files followed by an uninstall leaves an empty `.bashrc` without the bridge, the setup Git for Windows warns about. (claude-code)

[NOTE] zatpilot.env-uninstall.sh:500-501 - The printed undo command for `includeCoAuthoredBy` omits COPILOT_HOME, which the installer pins when it sets the value. (claude-code)

[NOTE] README.md:133-135 - "A target is removed only when it is a link into this checkout or a copy of the repo file" is broader than the script: the hook registration is removed even when it names another checkout (with a warning), and the PATH line and marker cache are removed by name.

[NOTE] zatpilot.env-uninstall.ps1:35-36 - `Get-Command bash.exe` returns the first bash.exe on PATH. With the inbox WSL feature, `C:\Windows\System32\bash.exe` sits in the system PATH ahead of Git's user PATH entry, so the launcher would hand off to WSL and fail at `cygpath`. It fails loudly. Copied from zatpilot.env-install.ps1, where it is pre-existing. Medium confidence.

[NOTE] tests/test-uninstall.sh:338, 357, 421 - The suite removes installed skill links with `rm -rf`, which on an account without symlink rights is a junction into the checkout. That relies on MSYS reporting junctions as links, which the uninstaller's `remove_dir_link` fallback treats as not guaranteed. /security confirmed that current Git Bash reports a junction as a link, and the installer relies on the same. Low confidence.

[NOTE] SPEC.md - The uninstaller does not advance a current acceptance criterion, and the spec's goal says "without adding machinery the course does not need". The trailer change does align with the global no-trailer rule.

/security also re-checked four carried installer NOTEs (`core.excludesfile` overwritten without saving the old value, a never-expiring skip marker with zat.env installed, the unquoted hook path, `%*` through the `.cmd` shims) and carries 11 NOTEs in files outside this scan; see SECURITY.md.

### Fixes Applied

- [WARN] zatpilot.env-uninstall.sh:465-487 - Only the include entries that match the aliases path are unset, each by its exact stored value with regex metacharacters escaped (portable to git before 2.30, which lacks `--fixed-value`), and each distinct value once, since a second `--unset-all` of the same value would exit 5 under `set -e`. The re-add loop is gone. tests/test-uninstall.sh seeds an include above a later section and fails if the uninstall moves it. /security replayed the escaping against metacharacter and near-miss values: only exact matches were removed.
- [WARN] zatpilot.env-uninstall.sh:141-144, 251-266, 301-306 - A `REMOVED` list records each path the run removes, or would remove under `--dry-run` (unlink_target entries, the hook JSON, the `.cmd` shims). The `.bak` restore also proceeds when this run removed the instructions link, and under `--dry-run` a directory counts as empty when every entry in it is on the list. A real run's behavior is unchanged. tests/test-uninstall.sh checks that a dry run prints the restore and the `rmdir` lines and does not list the `.bak` as kept.
- [WARN] zatpilot.env-uninstall.sh:387-401 - `.bash_profile` is removed only when it matches byte for byte the two lines the installer writes (`cmp -s` against a `printf`). tests/test-uninstall.sh asserts on Windows that the installer's bridge is created and then removed, and that a bridge with a third line saved without a final newline is kept.

### Accepted Risks

None.

---
*Prior review (2026-12-06): refresh review of origin/main..422b3e4; 0 BLOCK / 1 WARN (test-install.sh stand-in writes through a possible symlink, fixed) / 7 NOTE.*

<!-- REVIEW_META: {"date":"2026-12-07","commit":"bc44c64","reviewed_up_to":"bc44c64c8c94f0256d1cd03563603134fe5d50a7","base":"origin/main","tier":"refresh","block":0,"warn":3,"note":10} -->
