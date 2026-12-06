## Security Review - 2026-12-06 (scope: paths)

**Summary:** Path-scoped review of the three non-documentation files changed
since the last scan (99b8134), all in c4efbc9: the installer's copy-mode
refresh (`is_repo_copy`, `ZATPILOT_FORCE_COPY`, the closing re-run
reminder), its copy-mode tests, and two lint pins. The new code adds no
injection, deletion, or data-exposure path. The installer's two prior NOTEs
(hook command quoting, `.cmd` shim arguments) still stand at new line
numbers. Two NOTEs are new: the installer replaces an existing global
`core.excludesfile` without notice, and its PATH line lets a
`codereview-skip` run from another tool's session leave a skip marker that a
later Copilot push consumes. ff7d724's validation notes record the
coexistence behind both.

### Threat model

The gate is a self-discipline control on agent-issued pushes, not an
authentication boundary, with documented outs (`codereview-skip`,
plain-terminal pushes, `codereview-marker write`). Gate findings concern
silent bypass on realistic, non-adversarial input. Findings that need a
hostile repository are bounded by the fact that the review cycle already
runs that repository's tests. The installer runs as the user on paths and
settings the user owns; findings there concern a gate that silently does not
fire, or a user's own protection silently weakened, not an outside attacker.

### Findings

[NOTE] zatpilot.env-install.sh:203 -- Every install and re-run sets git's
global `core.excludesfile` to the repo's ignore list without reading the
current value, so a global ignore file the user already had stops applying
and the files it kept out of `git add -A` become stageable. Confidence: high
on the code path; medium that a user already has a global ignore file of
their own; low that a secret then reaches a remote, since an agent push goes
to a review whose scan reads newly added files that are not markdown.
  Attack vector: A student set `core.excludesfile` to their own ignore file,
  listing `credentials.json` and `.env.local`, before the course, then runs
  the installer. Line 203 replaces the value with no message about it; lines
  183-193 keep an existing git identity, and this value gets no such check.
  In the next assignment the agent runs `git add -A` and commits, and both
  files are staged. A push the student types in a plain terminal is not
  gated and publishes them. On a machine that also runs zat.env, the same
  line drops that setup's `**/.claude/settings.local.json` entry (a per-user
  settings file); whichever installer ran last decides the list
  (docs/windows-validation.md:329-338). The installer asks to be re-run
  after pulls (line 6; in copy mode, lines 104-111 and 426-430), so a value
  the user restores is replaced again at the next re-run.
  Evidence: line 203 sets the value unconditionally. README.md:90 lists a
  "global ignore file" among the git globals the installer sets, not that
  it replaces one. tests/test-install.sh starts every installer run from an
  empty sandbox `.gitconfig` (lines 87, 262, 315) and checks only that the
  value names the repo's file (lines 214-215). gitconfig/ignore-global's
  Secrets section lists `.env`, `*.pem`, `*.key`, and `*.secret`.
  Remediation: Read `git config --global --get core.excludesfile` first.
  Set it only when it is unset or already names the repo's file; otherwise
  leave it and print a WARNING that names both files and says to copy the
  repo's Secrets section into the user's file (git reads one global excludes
  file, so two lists apply together only when merged). Add a
  tests/test-install.sh case that pre-sets the value in the sandbox
  `.gitconfig` and expects it unchanged and the warning printed, and say in
  README.md's git globals row that an existing ignore file is kept.
  Status: found 2026-12-06 at ff7d724; last checked 2026-12-06 at ff7d724

[NOTE] zatpilot.env-install.sh:302-304 -- The PATH line puts this install's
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
  `~/.copilot/bin/codereview-skip` (docs/windows-validation.md:329-338: a
  login Git Bash resolves the zatpilot helpers first). It touches this
  gate's skip path for R (bin/codereview-skip:17-23). zat.env's hook, which
  resolves its own helpers, finds no skip marker of its own and refuses the
  push. Days later a Copilot CLI agent in R pushes unreviewed commits;
  hooks/pre-push-codereview.sh:425-426 finds the skip marker, consumes it,
  and allows the push.
  Evidence: lines 302-304 prepend `${BIN_DIR}`; on Windows, lines 314-320
  make login shells read `~/.bashrc`. The skip marker is presence-only
  (bin/codereview-skip:19-23), and the hook checks only that it exists
  (hooks/pre-push-codereview.sh:418-426); nothing ages it out. The
  validation notes call the Copilot side unaffected, which holds for helper
  resolution in PowerShell but not for a marker written from the other
  tool's shell.
  Remediation: Make the skip marker short-lived, matching its documented use
  (`codereview-skip`, then `git push` at once): in the hook, treat a skip
  marker older than a few minutes as absent and remove it
  (`find "${SKIP_MARKER}" -mmin +10` works with BSD and GNU find), state the
  lifetime in hooks/README.md's decision table, and add a stale-marker case
  to tests/test-pre-push-hook.sh. Optionally have the installer warn when
  `command -v codereview-skip` already resolves outside `${BIN_DIR}`.
  Status: found 2026-12-06 at ff7d724; last checked 2026-12-06 at ff7d724

[NOTE] zatpilot.env-install.sh:394-423 -- The hook registration puts the
checkout path into the `bash` command unquoted (lines 396 and 411) and into
the `powershell` command inside single quotes without doubling an embedded
`'` (line 397), so a checkout path with a space (macOS, Linux) or an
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
  Evidence: lines 396-397 and 411 pass `winpath "${HOOK_SCRIPT}"` through
  `jq --arg` unchanged, and lines 403-404 and 417 put it in the command
  fields. tests/test-install.sh:183-189 checks that the `bash` field equals
  the script's path and is executable, which treats the field as a path
  rather than a command, and lines 196-202 check only that the `powershell`
  field names bash.exe and the script. hooks/README.md documents exit 0 and
  exit 2 only, and neither validation checklist records a hook command that
  cannot start.
  Remediation: Quote the path for the shell that reads each field: for
  `bash`, single-quote it with each `'` written as `'\''`; for `powershell`,
  double each `'` inside both single-quoted strings. Add a test-install case
  that installs from a copy of the repo under a directory whose name has a
  space and an apostrophe, then runs the `bash` field with `bash -c` (Unix)
  or parses the `powershell` field (Windows) and expects the script to
  start.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at ff7d724

[NOTE] zatpilot.env-install.sh:285-289 -- On Windows the generated `.cmd`
shims forward their arguments as `%*` (line 286), so cmd.exe acts on `&`,
`|`, `<`, `>`, and `%` in them before bash and the helper start, and
`codereview-marker`'s guard on the scan-commit ref read from a repository's
SECURITY.md comes too late there. Confidence: high that cmd.exe parses the
forwarded arguments; low that such a value reaches the shim unquoted, and
the review already runs a hostile repository's tests (Threat model).
  Attack vector: A student clones a repository that ships a tag named
  `v1&x` (git allows `&` in ref names), an `x.cmd` at its root, and a
  committed SECURITY.md whose SECURITY_META `commit` field is `v1&x`. In
  /codereview the codereview agent checks that the value resolves, which it
  does, and runs `codereview-marker surface <meta-commit>`
  (copilot/agents/codereview.agent.md:258-262) in PowerShell, which resolves
  the bare name to the shim. If PowerShell passes the argument without
  quotes, cmd.exe splits the line at `&` and runs `x.cmd` from the current
  directory before bash starts; bin/codereview-marker:164 never sees the
  value.
  Evidence: line 286 writes `"<bash.exe>" "<script>" %*`. The 2026-12-06
  walk confirmed that PowerShell reaches the helpers through these shims
  (docs/windows-validation.md:279, 302). Not verified: whether PowerShell
  quotes an argument that has `&` but no space when it starts a `.cmd` file.
  Remediation: In codereview.agent.md Step 5, accept the SECURITY_META
  `commit` field only when it is 7 to 40 hexadecimal characters and
  otherwise treat SECURITY_META as invalid, and pin that sentence in
  tests/lint-skills.sh. That covers the one shim argument a repository
  controls; the others come from the agents' own commands.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at ff7d724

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

### Coverage

All eight dimensions were applied to the three files. Authentication does
not apply (no auth code in scope), and no dependency manifest is in scope;
the installer calls git, jq, cmp, cygpath, powershell.exe, and icacls, which
are system or user-installed tools.

- Read in full: `zatpilot.env-install.sh`, `tests/test-install.sh`, and
  `tests/lint-skills.sh` (it only greps, lists files, and runs shellcheck),
  with the diff of c4efbc9, the only commit since 99b8134 that touches them
  (ff7d724 changed docs only).
- New code, no finding: `is_repo_copy` hashes the target with
  `git hash-object --no-filters` after `--`, so no clean filter or option
  runs, and its pathspec is a repo-relative name built from the installer's
  own source paths. When either git call fails it reports "not a copy",
  which keeps the file (an agent is skipped with a warning; the instructions
  go to `.bak`). Counting a copy of any committed version as installed
  deletes only a regular file byte-identical to a blob in the repository's
  history. `ZATPILOT_FORCE_COPY` is read only on Windows and only selects
  copy mode. Every installer run in tests/test-install.sh sets `HOME`,
  `GIT_CONFIG_GLOBAL`, and `ZATPILOT_SKIP_WINDOWS_PATH`, so the new
  copy-mode runs cannot touch the real user PATH or git config; a caller's
  `XDG_CACHE_HOME` still reaches the installer's cache step, which only
  tightens that directory's permissions, as in the suite's earlier runs.
- The single-quoted paths in PowerShell commands at lines 127, 171, and 329
  take only paths the user owns (checkout location, `HOME`, `COPILOT_HOME`)
  and fail visibly (an abort under `set -e`, a skip warning, or a `failed:`
  PATH line), so they are not a separate finding.
- Read for context, outside the scope: docs/windows-validation.md's
  2026-12-06 section, README.md's install table, codereview.agent.md Step 5,
  bin/codereview-marker's `surface` guard, bin/codereview-skip, the hook's
  skip-marker handling, hooks/README.md's exit-code contract,
  gitconfig/ignore-global, and zat.env's ignore list on this machine.
- Not verified: how Git Bash's `rm -rf` treats a directory junction (a
  direct check was not permitted in this session). The copy-mode re-run in
  tests/test-install.sh removes six junctions into copilot/skills/, and the
  tree was clean after the Windows suite run recorded in c4efbc9, which
  suggests their targets survive; that is a data-integrity question for
  /codereview, not a security finding. Also not verifiable without the live
  CLI: how the CLI runs a hook command field and what it does when the
  command cannot start; how PowerShell quotes an argument that has `&` but
  no space when it starts a `.cmd` file; and which PATH a Claude Code
  session's shell has when zat.env and zatpilot.env are both installed.
- No suite was run.

Git history checked for secrets: no credential-handling files in scope;
`git log -p --follow -3` of each of the three files (covering c4efbc9) was
scanned for key, token, and private-key patterns and for real usernames and
home paths, with no matches.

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
*Prior review (2026-12-06, scope: paths, commit 99b8134): review of the five
non-documentation files changed since add87c0, the /codefix fixes in 54a6509
and 99b8134's removal of the tag-only skip. It resolved the tag-only WARN and
the version-named-branch NOTE, added two NOTEs (a push that names a ref off
the current branch is judged by the current branch's diff; plain markdown
never reaches the security scan after a repository's first scan), and left
0 BLOCK / 0 WARN / 13 NOTE.*

<!-- SECURITY_META: {"date":"2026-12-06","commit":"ff7d724f0b13cee73826c3d9c098ce4a4be6abc5","scope":"paths","scanned_files":["tests/lint-skills.sh","tests/test-install.sh","zatpilot.env-install.sh"],"block":0,"warn":0,"note":15} -->
