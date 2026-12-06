## Security Review - 2026-12-06 (scope: paths)

**Summary:** Path-scoped review of tests/test-install.sh, the only
non-documentation file changed since the last scan (ff7d724). Its change in
422b3e4 adds `ZATPILOT_FORCE_COPY` to the variables each installer run
unsets, which narrows what a caller's environment can steer and adds no
finding. Every installer run still keeps its writes inside a throwaway
sandbox. A post-fix pass re-read the file after /codefix's uncommitted
symlink guard (lines 354-359), which resolves the data-integrity concern
this entry passed to /codereview: the copy-mode section no longer writes
through a symlink into tracked repository files. No finding was open
against this file and none is new; the 15 NOTEs in other files are carried.

### Threat model

The gate is a self-discipline control on agent-issued pushes, not an
authentication boundary, with documented outs (`codereview-skip`,
plain-terminal pushes, `codereview-marker write`). Gate findings concern
silent bypass on realistic, non-adversarial input. Findings that need a
hostile repository are bounded by the fact that the review cycle already
runs that repository's tests. The installer runs as the user on paths and
settings the user owns; findings there concern a gate that silently does not
fire, or a user's own protection silently weakened, not an outside attacker.
The install suite runs that installer against throwaway directories;
findings there concern a run that reaches the user's real configuration.

### Findings

[NOTE] zatpilot.env-install.sh:203 -- Every install and re-run sets git's
global `core.excludesfile` to the repo's ignore list without reading the
current value, so a global ignore file the user already had stops applying
and the files it kept out of `git add -A` become stageable.
  Status: found 2026-12-06 at ff7d724; last checked 2026-12-06 at ff7d724; carried, not re-checked

[NOTE] zatpilot.env-install.sh:302-304 -- The PATH line puts this install's
`codereview-skip` ahead of another install's same-named helper in every
shell that reads `~/.bashrc` (`~/.zshrc` on macOS), so a "push now" in the
other tool's session can write a skip marker into this gate's cache, where
it waits with no expiry and lets the next Copilot CLI push in that
repository through unreviewed.
  Status: found 2026-12-06 at ff7d724; last checked 2026-12-06 at ff7d724; carried, not re-checked

[NOTE] zatpilot.env-install.sh:394-423 -- The hook registration puts the
checkout path into the `bash` command unquoted (lines 396 and 411) and into
the `powershell` command inside single quotes without doubling an embedded
`'` (line 397), so a checkout path with a space (macOS, Linux) or an
apostrophe (Windows) registers a gate command that cannot start.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at ff7d724; carried, not re-checked

[NOTE] zatpilot.env-install.sh:285-289 -- On Windows the generated `.cmd`
shims forward their arguments as `%*` (line 286), so cmd.exe acts on `&`,
`|`, `<`, `>`, and `%` in them before bash and the helper start, and
`codereview-marker`'s guard on the scan-commit ref read from a repository's
SECURITY.md comes too late there.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at ff7d724; carried, not re-checked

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

All eight dimensions were applied to tests/test-install.sh, read in full
with the diff of 422b3e4 and again after /codefix's uncommitted guard
(lines 354-359, closed at 393). Authentication does not apply (no auth
code), no dependency manifest is in scope (the suite calls git, jq, cmp,
find, grep, sed, mktemp, cygpath, and powershell.exe, which are system or
user-installed tools), and the file reads no model output.

- Sandbox: each of the three installer invocations (lines 84-94, 260-268,
  311-322) exports `HOME`, `GIT_CONFIG_GLOBAL`, `GIT_NAME`, `GIT_EMAIL`, and
  `ZATPILOT_SKIP_WINDOWS_PATH` and unsets `COPILOT_HOME` and
  `ZATPILOT_FORCE_COPY`; `install_into` adds back only the
  `ZATPILOT_FORCE_COPY=1` its two forced-copy callers pass (lines 324 and
  366). Read against the installer, which writes under `HOME` and the
  Copilot directory, through `git config --global`, and to the Windows user
  PATH only when `ZATPILOT_SKIP_WINDOWS_PATH` is empty, no run reaches the
  real `~/.copilot`, rc files, git config, or Windows PATH. A caller's
  `XDG_CACHE_HOME` still reaches the installer's cache step
  (zatpilot.env-install.sh:370-377), which only creates that directory or
  tightens its permissions. The suite's own git calls pin
  `GIT_CONFIG_GLOBAL` (lines 214-218 and 239) or only read this repository
  (lines 350 and 352).
- Considered, no finding: the `Get-Item` call at lines 68-69 single-quotes a
  path without doubling `'`, but the path is a `mktemp -d` directory under
  the caller's own temp directory, and an apostrophe there fails the check
  visibly rather than running anything. The `mktemp -d` results are not
  checked (lines 44, 77, 256, 309); a failure would put the sandbox paths
  under `/`, not the user's home, so the run fails or leaves files there
  without touching real configuration. The file has no secrets or real
  identities; it uses the accepted `Test User` / `test@test.invalid`
  placeholders.
- Data integrity, passed to /codereview rather than filed (no attacker
  path), resolved by the fix: the `>` writes into
  `${C3}/agents/codereview.agent.md`, `${C3}/copilot-instructions.md`, and
  `${C3}/agents/tester.agent.md` (lines 361, 362, and 364) now run only
  when none of the three is a symlink (lines 356-357). Otherwise the suite
  records a failure and skips the stale-copy block through line 392, so an
  installer change that stopped honoring `ZATPILOT_FORCE_COPY` fails the
  suite without replacing the repository's tracked agent and instructions
  files. The guard tests only the leaf paths. That holds under the current
  installer, which creates `${C3}` and `${C3}/agents` as real directories
  (zatpilot.env-install.sh:214 and 244) and copies with `cp -f` (line 137),
  so no hard link or linked parent directory carries a write into the
  repository. An installer change that linked a parent directory instead
  would pass the guard.
- Not verified: how Git Bash's `rm -rf` treats a directory junction (a
  direct check was again not permitted). On an account without symlink
  rights, the sandboxes removed at lines 78, 292, and 411 hold junctions into
  copilot/skills/. The ff7d724 /codereview entry records that Git Bash
  reports a junction as `-L` and that the tree was clean after the forced-copy
  run, whose switch to links removes such junctions with the same `rm -rf`;
  that suggests the targets survive.
- The test-side evidence cited by the carried `core.excludesfile` and
  hook-quoting NOTEs (lines 87, 262, 315, 214-215, 183-189, 196-202) is
  unchanged at HEAD and after the fix: the suite still has no case with a
  pre-set `core.excludesfile` or a checkout path containing a space or
  apostrophe.
- No suite was run; the post-fix pass ran only `bash -n` on the file.

Git history checked for secrets: no credential-handling files in scope.
`git log -p --follow` of tests/test-install.sh over all four commits that
touch it (9802e7f, 0ed95a7, c4efbc9, 422b3e4) was scanned on added lines for
key, token, and private-key patterns and for real names, email addresses,
and home paths, with no matches. The uncommitted fix's added lines were
scanned the same way, with no matches.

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
*Prior review (2026-12-06, scope: paths, commit ff7d724): review of the
three non-documentation files changed in c4efbc9 (the installer's copy-mode
refresh, its copy-mode tests, and two lint pins). The new code added no
injection, deletion, or data-exposure path; two NOTEs were new (the
installer replaces an existing global `core.excludesfile` without notice,
and its PATH line lets another tool's `codereview-skip` leave a skip marker
that a later Copilot push consumes), the two earlier installer NOTEs stood
at new line numbers, and the entry left 0 BLOCK / 0 WARN / 15 NOTE.*

<!-- SECURITY_META: {"date":"2026-12-06","commit":"422b3e4c2c8aab6ffa7d7e766b00cc629cd76edc","scope":"paths","scanned_files":["tests/test-install.sh"],"block":0,"warn":0,"note":15} -->
