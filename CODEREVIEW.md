## Review - 2026-12-06 (commit: ff7d724)

**Summary:** Full review of origin/main..ff7d724: c4efbc9 (installer: copy-mode
re-runs recognize a copy of any committed version as their own via
`is_repo_copy`, `ZATPILOT_FORCE_COPY` test hook, re-run reminder after "Done",
new copy-mode section in tests/test-install.sh) and ff7d724 (second live Windows
walk in docs/windows-validation.md, two carried SPEC.md criteria checked off).
Full suite on Windows 11 Git Bash: 846 of 846 checks across 5 suites. /security
scanned the three surface files: 0 BLOCK / 0 WARN, 2 new NOTEs. No BLOCK or WARN.

**External reviewers:**
None configured.

**Built-in review:**
`/code-review high`: 6 findings, 6 kept as NOTE after Step 6 (2 dismissed as non-issues on evidence, recorded below).

### Findings

[NOTE] SPEC.md:80-82 - The junction-and-copy criterion names "a Windows account that may not create symbolic links", but docs/windows-validation.md:311-318 records copy mode forced with `ZATPILOT_FORCE_COPY=1` on a Developer Mode machine. The forced path differs from the real one only in the probe result (zatpilot.env-install.sh:81-91), so the evidence is close, but the account condition the criterion names was not exercised. Medium confidence it matters. (also claude-code)
  Suggested fix: either confirm on a non-admin account without Developer Mode, or add a line to the walk notes saying the criterion was accepted on forced-copy evidence.

[NOTE] docs/windows-validation.md:317-318 - "`tests/test-install.sh` exercises both re-runs on every Windows machine" overstates coverage: the switch-to-links re-run (tests/test-install.sh:391-403) is skipped when the account cannot create symlinks. Low confidence it matters.

[NOTE] zatpilot.env-install.sh:152 - `git log --all` matches blobs from any ref (stash, other local or remote branches), not only versions the installer could have written. Combined with is_installed_link now accepting copies in symlink mode (line 175), a regular file on Linux or macOS that matches any such blob is removed without a .bak, where symlink mode used to move it aside. The content is recoverable from git, so the loss is bounded. Low confidence it matters. (also claude-code)

[NOTE] zatpilot.env-install.sh:167-168 - The comment says a junction looks like a plain directory to MSYS. On this machine Git Bash reports a junction as `-L` (checked directly), so line 164 catches junctions before the PowerShell branch. That is why the built-in review's two junction concerns do not occur: a copy-mode skill junction is replaced on the switch to symlink mode, and `rm -rf` unlinks it rather than descending (the tree, including copilot/skills/, was clean after the full suite ran the forced-copy test). The stale comment is pre-existing; it misleads the next reader. (also claude-code, both junction findings dismissed on this evidence)

[NOTE] tests/test-install.sh:313-322 - `install_into` unsets `COPILOT_HOME` but not `ZATPILOT_FORCE_COPY`, so a caller that already exported it runs the switch-to-links and earlier symlink assertions in copy mode and sees false failures. Low confidence it matters. (claude-code)
  Suggested fix: `unset ZATPILOT_FORCE_COPY` next to `unset COPILOT_HOME` in `install_into` and `run_installer`.

[NOTE] zatpilot.env-install.sh:273 - Pre-existing: in copy mode the bin-loop warning says "replacing with symlink" when it writes a copy. The new is_installed_link call silences it for the installer's own copies, so only a foreign file now sees the wrong wording. (claude-code)

[NOTE] zatpilot.env-install.sh:203 - From /security: every run overwrites git's global `core.excludesfile` without checking for an existing value, so a user's own global ignore file (or zat.env's on a shared machine) stops applying. Surfaced by the ff7d724 walk notes; code unchanged in this push.

[NOTE] zatpilot.env-install.sh:302-304 - From /security: with zat.env also installed, the PATH order can put this install's `codereview-skip` ahead of zat.env's, and the skip marker never expires (bin/codereview-skip:17-23), so a stray marker could pass a later Copilot push unreviewed. Low confidence on the trigger; not observed.

/security also carries 2 earlier installer NOTEs (unquoted hook path at zatpilot.env-install.sh:394-423; cmd.exe metacharacters through the `.cmd` shims at :285-289) and 11 NOTEs for files outside this scan; see SECURITY.md.

### Fixes Applied

None.

### Accepted Risks

None.

---
*Prior review (2026-12-06): light review of 867181f (BACKLOG entry for whole-repo pushes); 0 BLOCK / 0 WARN / 3 NOTE (BACKLOG entry omits `--tags` and the `:` refspec, user-facing coverage statements omit whole-repo pushes, entry spacing drift).*

<!-- REVIEW_META: {"date":"2026-12-06","commit":"ff7d724","reviewed_up_to":"ff7d724f0b13cee73826c3d9c098ce4a4be6abc5","base":"origin/main","tier":"full","block":0,"warn":0,"note":8} -->
