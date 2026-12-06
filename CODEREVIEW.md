## Review - 2026-12-06 (commit: 422b3e4)

**Summary:** Refresh review of origin/main..422b3e4. Focus: 422b3e4 (the test's installer runs now clear `ZATPILOT_FORCE_COPY`; the docs/windows-validation.md coverage sentence is corrected). Both changes are correct: the test's own link-mode probe ignores `ZATPILOT_FORCE_COPY`, so clearing it keeps the installer and the assertions on the same mode, and `install_into` still passes it explicitly through `env "$@"`. c4efbc9 and ff7d724 were reviewed at ff7d724 and checked here for interactions only. One WARN in pre-existing test code, auto-fixed in the working tree (uncommitted). Full suite on Windows 11 Git Bash: 846 of 846 checks across 5 suites before and after the fix. /security scanned tests/test-install.sh, then re-checked it after the fix: 0 BLOCK / 0 WARN, 15 NOTEs carried in other files.

**External reviewers:**
None configured.

**Built-in review:**
`/code-review high`: 8 findings. 1 kept as WARN (the same issue /security raised), 1 kept as NOTE, 4 matched NOTEs already carried from the prior entry, 2 dropped as about review-output files.

### Findings

[WARN] tests/test-install.sh:355-358 - The copy-mode section wrote with `>` into `${C3}/agents/codereview.agent.md`, `${C3}/copilot-instructions.md` and `${C3}/agents/tester.agent.md` even when the copy-shape check at line 338 had just failed. If those paths were symlinks (an installer regression that stops honoring `ZATPILOT_FORCE_COPY`, on an account that can create symlinks), the writes would go through the links and overwrite tracked repo files. Medium confidence. (also claude-code; also raised by /security) Fixed, see below.

[NOTE] zatpilot.env-install.sh:151-153 - `is_repo_copy` reads `git log --all --raw` without `-m`, so a blob that exists only as a merge result is not listed as the merge's new blob. A later non-merge commit to the file lists it as its old blob, which the ` ${blob} ` match catches, so the miss needs a merge-only blob that no later commit replaced except through another merge. The effect is a stale agent skipped as user content. Low confidence it matters. (claude-code)

[NOTE] SPEC.md:80-82 - Carried from the prior entry: the junction-and-copy criterion names an account that may not create symlinks, but the evidence is forced copy mode on a Developer Mode machine. (also claude-code)

[NOTE] zatpilot.env-install.sh:152, 175 - Carried: copies matching any `git log --all` blob count as installer-owned in symlink mode too, so on Linux or macOS such a file is removed without a .bak. Recoverable from git. (also claude-code)

[NOTE] zatpilot.env-install.sh:159, 167-168 - Carried: the comments say a junction looks like a plain directory to MSYS, but Git Bash reports it as `-L`, so line 164 catches junctions first. (also claude-code)

[NOTE] zatpilot.env-install.sh:273 - Carried, pre-existing: in copy mode the bin-loop warning says "replacing with symlink" when it writes a copy. (also claude-code)

[NOTE] zatpilot.env-install.sh:203 - Carried from /security: every run overwrites git's global `core.excludesfile` without reading the existing value.

[NOTE] zatpilot.env-install.sh:302-304 - Carried from /security: with zat.env also installed, PATH order can put this install's `codereview-skip` ahead of zat.env's, and the skip marker never expires.

/security also carries 2 earlier installer NOTEs (unquoted hook path at zatpilot.env-install.sh:394-423; cmd.exe metacharacters through the `.cmd` shims at :285-289) and 9 NOTEs for files outside this scan; see SECURITY.md.

### Fixes Applied

- [WARN] tests/test-install.sh:354-359, 393 - Before the stand-in writes, the test checks whether any of the three targets is a symlink. If one is, it records a `fail` and skips the stale-copy and foreign-file block; otherwise the block runs as before. The normal-path check count is unchanged (846 of 846). /security re-checked the fix: no new finding. It notes that the guard covers the files, not their parent directories. The current installer creates `${C3}/agents` as a real directory, so that is sufficient today.

### Accepted Risks

None.

---
*Prior review (2026-12-06): full review of origin/main..ff7d724 (copy-mode re-runs via `is_repo_copy`, second Windows walk); 0 BLOCK / 0 WARN / 8 NOTE, two of which 422b3e4 then fixed (the overstated coverage sentence and the missing `unset ZATPILOT_FORCE_COPY`).*

<!-- REVIEW_META: {"date":"2026-12-06","commit":"422b3e4","reviewed_up_to":"422b3e4c2c8aab6ffa7d7e766b00cc629cd76edc","base":"origin/main","tier":"refresh","block":0,"warn":1,"note":7} -->
