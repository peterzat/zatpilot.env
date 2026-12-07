## Security Review - 2026-12-07 (scope: paths)

**Summary:** Path-scoped review of copilot/agents/architect.agent.md, the
read-only advisory architecture-review agent. The file is a prompt with no
code, secrets, or outside input. One new NOTE: its `tools` list grants
`shell` although the file describes the role as read-only, so the cap does
not enforce that. The 15 earlier NOTEs are carried unchanged, for a total
of 16 (0 BLOCK, 0 WARN).

### Threat model

The gate is a self-discipline control on agent-issued pushes, not an
authentication boundary, with documented outs (`codereview-skip`,
plain-terminal pushes, `codereview-marker write`). Gate findings concern
silent bypass on realistic, non-adversarial input. Findings that need a
hostile repository are bounded by the fact that the review cycle already
runs that repository's tests. The installer and uninstaller run as the user
on paths and settings the user owns; findings there concern a gate that
silently does not fire, or a user's own content or protection silently
removed or weakened, not an outside attacker. The install and uninstall
suites run those scripts against throwaway directories; findings there
concern a run that reaches the user's real configuration.

### Findings

[NOTE] zatpilot.env-install.sh:204 -- Every install and re-run sets git's
global `core.excludesfile` to the repo's ignore list without reading the
current value, so a global ignore file the user already had stops applying
and the files it kept out of `git add -A` become stageable. Nothing records
the replaced value, so the uninstaller unsets it
(zatpilot.env-uninstall.sh:432-434) instead of restoring it, and after an
uninstall neither list applies. Confidence: high on the code path; medium
that a user already has a global ignore file of their own; low that a
secret then reaches a remote, since an agent push goes to a review whose
scan reads newly added files that are not markdown.
  Attack vector: A student set `core.excludesfile` to their own ignore file,
  listing `credentials.json` and `.env.local`, before the course, then runs
  the installer. Line 204 replaces the value with no message about it; lines
  184-194 keep an existing git identity, and this value gets no such check.
  In the next assignment the agent runs `git add -A` and commits, and both
  files are staged. A push the student types in a plain terminal is not
  gated and publishes them. At the end of the course the student runs the
  uninstaller, which finds the value naming this checkout's file, unsets
  it, and reports "unset core.excludesfile". Their own file stays unwired,
  and the repo's `.env`, `*.pem`, and `*.key` patterns no longer apply
  either. On a machine that also runs zat.env, whichever installer ran last
  decides the list (docs/windows-validation.md:334-337); an uninstall after
  this installer ran last leaves neither tool's list in force until
  zat.env's installer runs again. The installer asks to be re-run after
  pulls (line 6; in copy mode, lines 105-113 and 443-447), so a value the
  user restores is replaced again at the next re-run.
  Evidence: line 204 sets the value unconditionally and keeps no record of
  the one it replaced. zatpilot.env-uninstall.sh:429-437 unsets the value
  when it names this checkout's file and keeps any other; it has nothing to
  restore. README.md:92 lists a "global ignore file" among the git globals
  the installer sets, not that it replaces one. tests/test-install.sh starts
  every installer run from an empty sandbox `.gitconfig` (lines 103, 282,
  307, 360) and checks only that the value names the repo's file (lines
  230-231); tests/test-uninstall.sh:209-210 checks only that it is unset
  afterward. gitconfig/ignore-global's Secrets section lists `.env`,
  `*.pem`, `*.key`, and `*.secret`.
  Remediation: Read `git config --global --get core.excludesfile` first.
  Set it only when it is unset or already names the repo's file; otherwise
  leave it and print a WARNING that names both files and says to copy the
  repo's Secrets section into the user's file (git reads one global excludes
  file, so two lists apply together only when merged). With that change the
  uninstaller's unset returns the exact pre-install state and needs no
  edit. Add a tests/test-install.sh case that pre-sets the value in the
  sandbox `.gitconfig` and expects it unchanged and the warning printed, a
  tests/test-uninstall.sh case that expects the pre-set value to survive an
  install and uninstall, and say in README.md's git globals row that an
  existing ignore file is kept.
  Status: found 2026-12-06 at ff7d724; last checked 2026-12-07 at bc44c64

[NOTE] zatpilot.env-install.sh:303-305 -- The PATH line puts this install's
`codereview-skip` ahead of another install's same-named helper in every
shell that reads `~/.bashrc` (`~/.zshrc` on macOS), so a "push now" in the
other tool's session can write a skip marker into this gate's cache, where
it waits with no expiry and lets the next Copilot CLI push in that
repository through unreviewed. Confidence: high on the marker's lifetime;
low on the trigger, which needs both installs and a session shell that reads
the rc file, and was not observed.
  Attack vector: On a machine with zat.env and zatpilot.env installed, the
  user says "push now" in a Claude Code session in repository R. The session
  runs `codereview-skip`, which in a shell that reads `~/.bashrc` resolves to
  `~/.copilot/bin/codereview-skip` (docs/windows-validation.md:334-343: a
  login Git Bash resolves the zatpilot helpers first). It touches this
  gate's skip path for R (bin/codereview-skip:17-23). zat.env's hook, which
  resolves its own helpers, finds no skip marker of its own and refuses the
  push. Days later a Copilot CLI agent in R pushes unreviewed commits;
  hooks/pre-push-codereview.sh:425-426 finds the skip marker, consumes it,
  and allows the push.
  Evidence: lines 303-305 prepend `${BIN_DIR}`; on Windows, lines 315-321
  make login shells read `~/.bashrc`. The skip marker is presence-only
  (bin/codereview-skip:19-23), and the hook checks only that it exists
  (hooks/pre-push-codereview.sh:418-426); nothing ages it out. The
  uninstaller deletes the marker cache, and any skip marker waiting in it,
  only when it runs (zatpilot.env-uninstall.sh:415-422). The validation
  notes call the Copilot side unaffected (docs/windows-validation.md:342-343),
  which holds for helper resolution in PowerShell but not for a marker
  written from the other tool's shell.
  Remediation: Make the skip marker short-lived, matching its documented use
  (`codereview-skip`, then `git push` at once): in the hook, treat a skip
  marker older than a few minutes as absent and remove it
  (`find "${SKIP_MARKER}" -mmin +10` works with BSD and GNU find), state the
  lifetime in hooks/README.md's decision table, and add a stale-marker case
  to tests/test-pre-push-hook.sh. Optionally have the installer warn when
  `command -v codereview-skip` already resolves outside `${BIN_DIR}`.
  Status: found 2026-12-06 at ff7d724; last checked 2026-12-07 at bc44c64

[NOTE] zatpilot.env-install.sh:395-424 -- The hook registration puts the
checkout path into the `bash` command unquoted (lines 397 and 412) and into
the `powershell` command inside single quotes without doubling an embedded
`'` (line 398), so a checkout path with a space (macOS, Linux) or an
apostrophe (Windows) registers a gate command that cannot start. Confidence:
high that the command is malformed; low on the outcome, since how the CLI
treats a hook command that fails to start is unverified.
  Attack vector: A macOS student clones the repo into `~/Documents/CS 101/`,
  or a Windows student whose user folder name contains an apostrophe clones
  it under their home, and runs the installer. The registered command splits
  at the space, or ends PowerShell's string at the apostrophe, so every
  preToolUse call runs a command that fails before the hook script starts.
  If the CLI treats that failure like any exit other than 2 and proceeds,
  the gate is absent for every push, with no visible error.
  Evidence: lines 397-398 and 412 pass `winpath "${HOOK_SCRIPT}"` through
  `jq --arg` unchanged, and lines 404-405 and 418 put it in the command
  fields. tests/test-install.sh:199-205 checks that the `bash` field equals
  the script's path and is executable, which treats the field as a path
  rather than a command, and lines 212-218 check only that the `powershell`
  field names bash.exe and the script. hooks/README.md documents exit 0 and
  exit 2 only, and neither validation checklist records a hook command that
  cannot start.
  Remediation: Quote the path for the shell that reads each field: for
  `bash`, single-quote it with each `'` written as `'\''`; for `powershell`,
  double each `'` inside both single-quoted strings. The uninstaller reads
  the `bash` field back with sed and compares it to the bare script path
  (zatpilot.env-uninstall.sh:268-269), so strip that quoting there in the
  same change, or every uninstall warns that the registration names another
  checkout. Add a test-install case that installs from a copy of the repo
  under a directory whose name has a space and an apostrophe, then runs the
  `bash` field with `bash -c` (Unix) or parses the `powershell` field
  (Windows) and expects the script to start.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-07 at bc44c64

[NOTE] zatpilot.env-install.sh:286-290 -- On Windows the generated `.cmd`
shims forward their arguments as `%*` (line 287), so cmd.exe acts on `&`,
`|`, `<`, `>`, and `%` in them before bash and the helper start, and
`codereview-marker`'s guard on the scan-commit ref read from a repository's
SECURITY.md comes too late there. Confidence: high that cmd.exe parses the
forwarded arguments; low that such a value reaches the shim unquoted, and
the review already runs a hostile repository's tests (Threat model).
  Attack vector: A student clones a repository that ships a tag named
  `v1&x` (git allows `&` in ref names), an `x.cmd` at its root, and a
  committed SECURITY.md whose metadata footer's `commit` field is `v1&x`. In
  /codereview the codereview agent checks that the value resolves, which it
  does, and runs `codereview-marker surface <meta-commit>`
  (copilot/agents/codereview.agent.md:258-262) in PowerShell, which resolves
  the bare name to the shim. If PowerShell passes the argument without
  quotes, cmd.exe splits the line at `&` and runs `x.cmd` from the current
  directory before bash starts; bin/codereview-marker:164 never sees the
  value.
  Evidence: line 287 writes `"<bash.exe>" "<script>" %*`. The 2026-12-06
  walk confirmed that PowerShell reaches the helpers through these shims
  (docs/windows-validation.md:279, 302). Not verified: whether PowerShell
  quotes an argument that has `&` but no space when it starts a `.cmd` file.
  Remediation: In codereview.agent.md Step 5, accept the metadata footer's
  `commit` field only when it is 7 to 40 hexadecimal characters and
  otherwise treat the footer as invalid, and pin that sentence in
  tests/lint-skills.sh. That covers the one shim argument a repository
  controls; the others come from the agents' own commands.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-07 at bc44c64

[NOTE] hooks/pre-push-codereview.sh:447 -- The gate judges every push by the
current branch's diff against its upstream, so a push that names a branch or
tag outside the current branch's history is let through as nothing to
review, or on the current branch's marker, while it uploads commits no
review read.
  Status: found 2026-12-06 at 99b8134; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] hooks/pre-push-codereview.sh:162 -- Push detection misses a push
behind a wrapper option that takes a word or decimal argument, a push inside
a backtick command substitution, `git subtree push`, and
`gh repo create --push` when gh is named by path or with `.exe`.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] hooks/pre-push-codereview.sh:395 -- The hook judges the repository at
its own working directory, so a push aimed at another directory is judged
against the wrong repository, or not judged at all when the hook's directory
is not a repository.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] hooks/pre-push-codereview.sh:345-361 -- The fallback for a changed
payload shape covers keys inside `toolArgs` but not `toolName` or `toolArgs`
themselves, and a payload jq cannot read as one JSON value abstains as well,
so either change opens the gate silently.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] hooks/pre-push-codereview.sh:347-360 -- The toolName filter also
admits the CLI's session-input tools (`write_bash`, `write_powershell`),
whose arguments carry keystrokes rather than a command, and the fallback
scan misreads them: `git push{enter}` is not detected, and a session ID
joined in front of the input takes git out of command position.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] hooks/pre-push-codereview.sh:190 -- Detection starts a subshell for
every `git` word in a command, once per walk, so a large write-then-push
command could keep the hook past the 30 s `timeoutSec` on Git Bash for
Windows, and a timeout fails open.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] bin/codereview-marker:168 -- The marker hash and the security surface
read only the net diff from the push base, so a file added in one unpushed
commit and removed in a later one is pushed into the remote's history
without any review or scan reading it.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] bin/codereview-marker:186-190 -- A repository's committed
`.gitmodules` can set `ignore = all` for a submodule, which hides that
submodule's pointer changes from every diff the marker script runs.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] bin/codereview-marker:154 -- Plain markdown is left out of the
security surface, so after a repository's first scan no security scan reads
a changed `.md` file, and a full review has no step that checks those files
for secrets.
  Status: found 2026-12-06 at 99b8134; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] tests/test-pre-push-hook.sh:141 -- A committed test string embeds a
real developer home path.
  Status: found 2026-08-04 at d316277; last checked 2026-12-06 at 99b8134; carried, not re-checked

[NOTE] bin/spec-backlog-apply:38 -- The script follows BACKLOG.md when it is
a symlink: `purge-origin` copies the link target's contents into the
repository's BACKLOG.md, and `append` writes through the link.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0; carried, not re-checked

[NOTE] copilot/agents/architect.agent.md:9 -- The agent is described as a
"read-only advisory role" (lines 6-7) that "produces no persistent file",
but its `tools` list includes `shell`, which can write, delete, or run
commands, so the tool cap does not enforce the read-only intent.
Confidence: medium on the gap; low on impact, since the same `shell` grant
appears in codereview.agent.md:12 and the agents run as the user in the
user's own checkout.
  Attack vector: The agent reads the whole repository, including content a
  cloned or contributed repository controls (README, AGENTS.md, source
  comments). Text there that the model follows as an instruction can make
  it run a shell command, and nothing in the tool list stops a write or
  network call. This needs a hostile or careless repository, and the
  review cycle already runs that repository's tests, so the added exposure
  is small.
  Evidence: line 9 reads `tools: ["shell", "read", "grep", "glob"]`; lines
  6-8 comment that the restriction is read-only and its syntax is still to
  be validated in docs/mac-validation.md and docs/windows-validation.md.
  Remediation: Drop `shell` if the agent only needs to read (`read`,
  `grep`, `glob` cover file access), or keep it and state in the file that
  it is allowed only for read-only git and listing commands. The validation
  docs' result should decide which.
  Status: found 2026-12-07 at d2883bc; last checked 2026-12-07 at d2883bc

### Coverage

This pass: copilot/agents/architect.agent.md, read in full, against all
eight dimensions. Authentication, dependencies, and infrastructure do not
apply (a prompt file with no code or manifest). The file takes no outside
input beyond the dispatch focus, tells the agent to write nothing, and
tells it to skip no check. Git history checked for secrets: the file has
no credential content; none found. The notes below on the seven files
are from the prior pass and were not re-checked.

All eight dimensions were applied to the seven files, each read in full,
with the diffs of 4d5351a, 4f114e9, and f0bf070. Authentication does not
apply (no auth code). No dependency manifest is in scope: the scripts call
git, sed, awk, grep, cmp, mktemp, cygpath, icacls, powershell.exe, jq (the
installer only), and the `copilot` CLI. No file reads model output.
AGENTS.md is the repo's own agent instructions; its new install/uninstall
symmetry rule takes no outside input and tells no agent to skip the gate or
weaken a check.

- Uninstaller deletions: every mutation goes through `run`
  (zatpilot.env-uninstall.sh:124-132), so `--dry-run` changes nothing, and
  `classify` only reads (readlink, `Get-Item`, `git hash-object` without
  `-w`, `git log`). A link or junction is removed only when its target
  matches the repo source after `pathkey` (lines 169-190). A regular file
  is removed only when `is_repo_copy` matches a committed blob (line 195).
  A directory is removed only by `rmdir` when it is empty and not a link
  (lines 245-252). A junction that presents as a plain directory is removed
  only by the non-recursive `Directory::Delete(path, $false)` (lines
  217-218). The one recursive delete is the marker cache (line 418), whose
  path always ends in `/copilot-codereview`. Checked in the scratchpad this
  scan: Git Bash reports a directory junction as `-L`, and `rm -f` on it
  (the path `remove_dir_link` takes at line 215) removed the junction and
  left the target's file in place.
- Sandbox: every installer and uninstaller run in tests/test-uninstall.sh
  (`in_sandbox` at lines 62-75, the dry-run capture at 264-271, the
  forced-copy install at 402-411) exports `HOME`, `GIT_CONFIG_GLOBAL`, and
  `ZATPILOT_SKIP_WINDOWS_PATH` and unsets `COPILOT_HOME` and
  `XDG_CACHE_HOME`. The cache `rm -rf` and the Windows PATH edit
  (zatpilot.env-uninstall.sh:387-405) therefore stay in the sandbox. A stub
  `copilot` is first on PATH for every run in both suites
  (test-uninstall.sh:81-88, test-install.sh:86-95), and the installer's call
  also pins `COPILOT_HOME` to the directory it wires
  (zatpilot.env-install.sh:435), so no run writes the real CLI settings.
  The suites' own git calls pin `GIT_CONFIG_GLOBAL` or only read this
  repository. In tests/test-install.sh a caller's `XDG_CACHE_HOME` still
  reaches the installer's cache step (zatpilot.env-install.sh:371-378),
  which only creates that directory or tightens its permissions.
- Not verified: `rm -rf` over a directory that holds a junction (a direct
  check was again not permitted). On an account without symlink rights,
  test-uninstall.sh:282 removes a sandbox that still holds the full install
  (the dry run changes nothing). Lines 301 and 365 remove an installed
  skill junction directly, and test-install.sh:78, 337, and 456 remove
  sandboxes that hold junctions into copilot/skills/. rm does not descend
  into an entry that lstat reports as a link, and a junction reports as one
  (checked above), so the targets very likely survive.
- Considered, no finding:
  - zatpilot.env-uninstall.ps1:73 and 79 single-quote the checkout path and
    join the arguments unquoted into a `bash -lc` string, as
    zatpilot.env-install.ps1:85 and 91 do. The arguments are the invoking
    user's own, and an apostrophe in the path fails the run visibly.
  - The uninstaller's PowerShell strings single-quote paths without
    doubling `'` (lines 184, 218, 391). An apostrophe makes the command
    fail to parse, so the target is kept as foreign or the step reports
    failure, and nothing runs.
  - `remove_path_line` (lines 347-357) stages the rc file in a `mktemp`
    file (mode 0600, in the user's temp directory), which an interrupted
    run can leave behind.
  - The registration is removed even when it names another checkout, with
    a printed warning (lines 268-274).
  - The PATH-line match (line 351) removes every `export PATH=` line that
    carries the installer's marker, including one from another
    `COPILOT_HOME`, as documented.
  - `includeCoAuthoredBy false` (zatpilot.env-install.sh:433-440) is a
    printed, documented preference (README.md:91, 94-98), not a protection,
    and the uninstaller prints its undo (lines 478-479).
  - tests/lint-skills.sh only reads the repository. Its `rm -rf` pin (line
    547) matches one spelling, so the repo-survival property rests on
    test-uninstall.sh:185-191 and 383-387.
- Data integrity, passed to /codereview rather than filed (no attacker
  path): the `.bash_profile` test (zatpilot.env-uninstall.sh:371-379)
  deletes the file when it holds the installer's comment and `wc -l` counts
  two newlines. A file whose second line was replaced, or that gained a
  third line with no final newline (Windows Notepad saves that way), is
  removed along with the user's line. Comparing the whole file with the two
  lines the installer writes (zatpilot.env-install.sh:317-318) would keep
  it.
- The test-side evidence for the carried `core.excludesfile` and
  hook-quoting NOTEs is unchanged: neither suite has a case with a pre-set
  `core.excludesfile` or a checkout path containing a space or apostrophe.
- No suite was run. On scratch files under git 2.55.0 this scan replayed
  `--unset-all` then `--add` for `include.path`, and `--fixed-value
  --unset-all`. It also confirmed that `git config --global` reads only
  `~/.gitconfig` when that file exists, so the rewrite does not pull in
  `$XDG_CONFIG_HOME/git/config` includes.
- Post-fix pass over zatpilot.env-uninstall.sh and tests/test-uninstall.sh,
  both read in full with the uncommitted /codefix diff. The `include.path`
  NOTE is resolved: lines 472-483 unset only the values whose `pathkey`
  names this checkout's aliases file, once per distinct value (lines
  476-477), with `--unset-all` and an anchored pattern built from the
  stored value with every ERE metacharacter escaped (lines 478-479). The
  user's other includes are never touched, so they keep their place and
  are never absent. Replayed with `git config --file` on scratch files
  under git 2.55.0.windows.3: after an installer-style `--add`, the pattern
  removed only the aliases line and the user's include stayed above
  `[user]`; for a value holding `( ) + [ ] { } . $ ^ | ? * \` it removed
  both copies and kept four near misses (a suffix, a prefix, and each `.`
  replaced in turn); a second unset of a removed value exits 5, which the
  dedupe avoids under `set -e`. tests/test-uninstall.sh:110-114 seeds an
  include above a later section before the install, and lines 236-242 fail
  if the uninstall moves it.
- Post-fix, the `.bash_profile` concern under "Data integrity" above is
  resolved: lines 393-395 remove the file only when it equals, byte for
  byte, the two lines zatpilot.env-install.sh:317-318 writes. Checked in
  this shell: the installer's file compares equal; a bridge with a third
  line and no final newline, and one with CRLF endings, do not, though
  `wc -l` counts two newlines in all three. A failed process substitution
  makes `cmp` exit 2, which keeps the file. The suite checks the removal
  (lines 244-250) and the edited bridge (lines 271-282).
- Post-fix, the dry-run tracking (`REMOVED`, lines 141-144) changes what a
  dry run prints, not what a real run removes. In a real run `set -e` stops
  the script before a failed removal is recorded, `prune_empty_dir` (lines
  251-266) still ends in a non-recursive `rmdir`, and the `.bak` restore
  (lines 304-306) differs from before only when the target is present after
  this run removed it, which outside a dry run needs another process to
  recreate it in between. Every mutation still goes through `run`.
- Post-fix, the suite's new writes (`early.gitconfig` and the seeded
  `.gitconfig`, a `.bash_profile` in the `mktemp -d` HOME, an instructions
  file in `DRY_HOME`) land in sandboxes, and the new uninstaller run goes
  through `in_sandbox`. On Windows the seeded include (line 113) is written
  by `printf` in MSYS form, which native git does not resolve (replayed: an
  include in that form was not read, the same file in Windows form was), so
  it names a path outside the sandbox that does not exist. The check reads
  only line positions, so it still holds. Considered, no finding.
- Post-fix: no new finding in either file, and the uncommitted diff adds no
  key, token, email address, home path, or name. Line numbers into these
  two files elsewhere in this entry are from the pre-fix scan. Apart from
  the changes above, the code they cite is unchanged and now sits up to 22
  lines lower in the uninstaller and up to 56 lines lower in the suite.
  `rm -rf` over a sandbox holding a junction (now test-uninstall.sh:338,
  357, and 421) remains unverified; this pass could not run `rm -rf` even
  in the scratchpad.

Git history checked for secrets: no credential-handling files in scope.
`git log -p 422b3e4..HEAD` for the seven files (4d5351a, 4f114e9, f0bf070)
was scanned on added lines for key, token, and private-key patterns and for
email addresses, home paths, and real names. The only match is the accepted
`test@test.invalid` placeholder.

### Accepted Risks

Carried forward from the prior review; all remain applicable.

- Hook timeouts fail open (the CLI proceeds as if allowed if the hook exceeds
  `timeoutSec`). Documented in hooks/README.md and README.md; the script is
  kept fast and network-free to stay well under the 30s budget.
- The CLI overrides the hook after 8 consecutive deny decisions. Documented in
  hooks/README.md; the deny reason routes the model into `/codereview` on the
  first block so a compliant session never approaches the limit.
- The gate guards only pushes issued through the CLI agent's shell tool, not
  pushes from a plain terminal, and the one-shot `codereview-skip` bypass
  exists by design. This is the intended scope of a discipline gate.
- Author attribution (name, GitHub URLs, copyright) in LICENSE, NOTICE, and
  README is intentional authorship metadata in the author's own repository, not
  accidental PII. Test placeholders use `test@test.invalid` / `test@example`.

---
*Prior review (2026-12-07, scope: paths, commit bc44c64): review of the new
uninstaller, its PowerShell launcher and test suite, the installer's
`includeCoAuthoredBy` step and stub-CLI tests, the lint pins, and AGENTS.md.
The one new NOTE (the `include.path` rewrite) was resolved after a post-fix
pass, and the entry left 0 BLOCK / 0 WARN / 15 NOTE.*

<!-- SECURITY_META: {"date":"2026-12-07","commit":"d2883bc934c53885802db78d8feb3c57e3212187","scope":"paths","scanned_files":["AGENTS.md","copilot/agents/architect.agent.md","tests/lint-skills.sh","tests/test-install.sh","tests/test-uninstall.sh","zatpilot.env-install.sh","zatpilot.env-uninstall.ps1","zatpilot.env-uninstall.sh"],"block":0,"warn":0,"note":16} -->
