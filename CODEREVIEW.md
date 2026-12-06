## Review - 2026-12-06 (commit: add87c0)

**Summary:** Full review of the four unpushed commits (e86ecaf..add87c0): the
push-first rule, the uncommitted-changes check, `gh repo create --push`
refusal, and Windows CRLF and drive-path shapes in the pre-push hook;
`codereview-marker uncommitted` and `surface`; the review-prompt re-baseline
across the codereview, security, architect, and tester agents; the light-tier
narrowing; README and validation docs. Six WARNs were fixed over three
/codefix cycles (two of them regressions introduced and caught inside the
cycle). One WARN is held for a user decision. Suite 809/809 before, 828/828
after.

**External reviewers:**
None configured.

**Built-in review:**
`/code-review high`: 7 findings, 7 kept after Step 6 (2 as WARN, 5 as NOTE).

### Findings

[WARN] hooks/pre-push-codereview.sh:475 - A tag-only push is allowed without checking whether it uploads unreviewed commits (security). Requires a user decision; not for /codefix.
  Evidence: `is_tag_only_push` exits before the repo and marker checks. With an unpushed, unreviewed commit tagged `v1.0`, `git push origin v1.0` and `git push --tags` are let through (security reproduced) while `git push` is denied. Git sends every commit the tag reaches that the remote lacks, so "tag pushes carry no code content" holds only when those commits are already on the remote. Pre-existing gate policy, not introduced by this diff.
  Suggested fix: choose between (a) dropping the tag-only abstain so every tag push goes through the marker check (simple; a review for every release tag), or (b) moving the tag check after the repo check and abstaining only when `git rev-list -n 1 <tag sources> --not --remotes` prints nothing (keeps the cheap path; more gate code). Either also closes the `v2`-branch-read-as-tag NOTE.

[NOTE] hooks/pre-push-codereview.sh:233 - `_strip_comment_lines` can hide an earlier statement (also claude-code). Medium confidence that it matters.
  Evidence: a `#` line inside a multi-line quoted string is not a comment, but the strip deletes it, so `("<newline># "; git commit -am wip )<newline>git push` passes the push-first rule (reproduced). Needs deliberately contrived quoting; a script file containing a push already bypasses the gate, which does not defend against deliberate evasion.
  Suggested fix: strip only comment lines with no quote, backtick, or `$` characters.

[NOTE] hooks/pre-push-codereview.sh:481 - The hook judges the current directory, not the push target (also claude-code, security). `git -C <repo> push` from outside any repo abstains. SPEC.md records not following `git -C` as deliberate; pre-existing.

[NOTE] hooks/pre-push-codereview.sh:162 - Residual detection gaps (also claude-code, security): wrapper options that take an argument (`sudo -u bob git push`, `env -u FOO git push`, `timeout 1.5 git push`), backtick command substitution, and gh named by path or as gh.exe. Pre-existing and uncommon.

[NOTE] hooks/pre-push-codereview.sh:191 - Detection cost grew with the three normalized forms (security). A 68 KB write-then-push command spawns 635 processes in 1.9 s on Linux (428 in 0.9 s at add87c0). Windows Git Bash forks are slower; a very long command could approach the 30 s timeout, which fails open. Low likelihood; worth timing in the Windows validation pass.

[NOTE] hooks/pre-push-codereview.sh:428 - The toolName filter also matches session-input tools (`write_bash`, `write_powershell`) whose arguments are keystrokes (security). Low confidence: tool names come from CLI descriptions, not an observed payload.

[NOTE] bin/codereview-marker:147 - `in_surface` matches instruction-file names case-sensitively (claude-code). Low confidence. Lowercase `agents.md`/`claude.md` and `CLAUDE.local.md` count as plain markdown.

[NOTE] bin/codereview-marker:168 - The gate and the security surface see only the net change since the base (security). A file committed and removed again in a later unpushed commit reaches remote history unread. Whether to scan per-commit content is a design choice.

[NOTE] bin/codereview-marker:186 - A submodule with `ignore = all` in .gitmodules hides a pointer change from the marker hash (security). Fix: `--ignore-submodules=dirty` on the marker's `git diff` calls.

[NOTE] copilot/agents/codereview.agent.md:143 - Bare-name `codereview-marker` can resolve to zat.env's copy on a machine with both harnesses (this one does), whose surface list omits `*.agent.md` and whose markers live in another cache dir. Low confidence it matters on course machines; the bare-name rule predates this diff. This review computed the security scope with the repo's own `bin/codereview-marker surface` so the agent files were scanned.

[NOTE] Other security NOTEs as recorded in SECURITY.md: installer registers the hook path unquoted (zatpilot.env-install.sh:375, :389-400); a renamed `toolName`/`toolArgs` key opens the gate; a version-named branch (`v2`) is read as a tag (carried); Windows `.cmd` shims re-parse arguments (low); `bin/spec-backlog-apply` follows a symlinked BACKLOG.md (low); a test string contains a home-directory path (tests/test-pre-push-hook.sh:141, carried).

### Fixes Applied

- [WARN] hooks/pre-push-codereview.sh:487 - The uncommitted-files deny no longer dies with exit 141 on a long list: new `_file_list` uses `sed -n '1,20p'` and appends "(and N more; run codereview-marker uncommitted for the full list)". Test with 700 files (about 94 KB of names). (security; claude-code for the truncation)
- [WARN] hooks/pre-push-codereview.sh:462 - The nothing-to-review exit now runs `codereview-marker uncommitted` (fail closed on error) and denies, naming the files and saying to commit or stash, when uncommitted edits undo a commit. Hook header and hooks/README.md contract updated. (claude-code)
- [WARN] bin/codereview-marker:168 - `list_surface` passes `--no-renames`, so a code file renamed to markdown lists its source path. Marker test added. (claude-code)
- [WARN] hooks/pre-push-codereview.sh:95, :170 - Pushes split with a line continuation and git named by path or as git.exe (any case) are detected; `git push --tags \<newline>origin main` is no longer read as tag-only. Tests for each form. (security)
- [WARN] hooks/pre-push-codereview.sh:107 - Regression from the fix above: joining backslash-newline on every shell hid `cd .\hw3\<newline>git push`. Every check now judges three normalized forms (raw, backslash-joined, backtick-joined) through `_NORM_MODE` and keeps the strictest result; PowerShell backtick continuation is detected too. (security post-fix)
- [WARN] hooks/pre-push-codereview.sh:446 - Same regression in `is_gh_repo_create_push`, which now loops over the three forms. Four deny tests added. (security post-fix)

### Accepted Risks

None.

---
*Prior review (2026-08-04): light review of README column alignment and the
"below the fold" wording; no findings; suite 666/666.*

<!-- REVIEW_META: {"date":"2026-12-06","commit":"add87c0","reviewed_up_to":"add87c0b63bcf14f92b14a0f4d510386fb45b6d5","base":"origin/main","tier":"full","block":0,"warn":1,"note":11,"diff_hash":"fc2d41ce3ca00758","tests_pass":828,"tests_fail":0} -->
