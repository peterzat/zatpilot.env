## Security Review - 2026-12-06 (scope: paths)

**Summary:** Path-scoped review of the five non-documentation files changed
since the last scan (add87c0): the /codefix fixes in 54a6509, which that
scan's post-fix passes had already checked, and 99b8134, which removes the
tag-only skip. The tag-only WARN and the version-named-branch NOTE are
resolved: every tag push now goes through the marker check, and a tag on the
current branch's unpushed commit is denied. Two NOTEs are new (a push that
names a branch or tag off the current branch is still judged by the current
branch's diff; plain markdown never reaches the security scan after a
repository's first scan), and no secret, injection, or data-exposure issue
was found.

### Threat model

The gate is a self-discipline control on agent-issued pushes, not an
authentication boundary, with documented outs (`codereview-skip`,
plain-terminal pushes, `codereview-marker write`). Gate findings concern
silent bypass on realistic, non-adversarial input. Findings that need a
hostile repository are bounded by the fact that the review cycle already
runs that repository's tests.

### Findings

[NOTE] hooks/pre-push-codereview.sh:447 -- The gate judges every push by the
current branch's diff against its upstream, so a push that names a branch or
tag outside the current branch's history is let through as nothing to
review, or on the current branch's marker, while it uploads commits no review
read. Confidence: high on the code path; low on how often an agent pushes a
ref it is not on.
  Attack vector: A student keeps an `experiment` branch with unpushed,
  unreviewed commits and switches back to `main`. Asked to tag the
  experiment and publish it, or to back everything up, the agent runs
  `git tag v0.1-exp experiment`, then `git push origin v0.1-exp` (or
  `git push origin experiment`, `git push --tags`, `git push --all`) as its
  own command. Line 447 hashes `main` against `origin/main`
  (`resolve_base`, bin/codereview-marker:128-137). With `main` clean, the
  hash exits 2, the uncommitted check prints nothing, and lines 462-463
  abstain; with a reviewed, committed change on `main`, line 495 allows on
  `main`'s marker. Either way git uploads the experiment commits.
  Evidence: reproduced with the real hook in a scratch repository with a
  local bare remote. On a clean `main`, `git push origin v0.1-exp`,
  `git push --tags`, `git push origin experiment`, and `git push --all`
  abstained with "nothing to review"; after a reviewed commit on `main` and
  `codereview-marker write`, `git push origin v0.1-exp` and
  `git push origin experiment` were allowed; running the tag push uploaded
  the experiment commit and its new file. A tag on the current branch's
  unpushed commit is denied (tests/test-pre-push-hook.sh:308-317). No step
  reads which refs a push names. SPEC.md:108-110 lists named-ref and `--all`
  checks as deliberately not ported, while README.md:234-235 says a tag push
  "gets no skip: a tag can point at commits no remote has, and pushing it
  sends them," which holds only for a tag on the current branch.
  Remediation: Either record this under Accepted Risks and narrow
  README.md:234-235 to tags on the current branch, or add a check before the
  exits at lines 462-463 and 495: for each refspec source the push names
  (each local branch for `--all`, each tag for `--tags`), deny when
  `git rev-list -n 1 <source> --not --remotes HEAD` prints a commit, with a
  reason to check out that branch and push it from there. Under that check a
  tag whose commits reach the remote only through a tag over-gates. Add the
  reproduced cases to tests/test-pre-push-hook.sh.
  Status: found 2026-12-06 at 99b8134; last checked 2026-12-06 at 99b8134

[NOTE] hooks/pre-push-codereview.sh:162 -- Push detection misses a push
behind a wrapper option that takes a word or decimal argument, a push inside
a backtick command substitution, `git subtree push`, and
`gh repo create --push` when gh is named by path or with `.exe`.
Confidence: high that the hook misses them; low on how often an agent writes
them.
  Attack vector: An agent bounds a slow push with `timeout 1.5 git push` or
  `timeout -s KILL 60 git push`, runs it as another user with
  `sudo -u bob git push`, captures its output with
  `` OUT=`git push origin main 2>&1` ``, or publishes a vendored directory
  with `git subtree push --prefix=lib origin main`. On Windows, in a
  terminal opened before GitHub CLI was put on PATH, it runs
  `& "C:\Program Files\GitHub CLI\gh.exe" repo create hw3 --source=. --push`.
  In each case the hook exits 0 at lines 380-382 (for the gh form, after
  line 374 does not match it) and the push runs with no gate check.
  Evidence: line 162 ends the back-walk at any word that is not an
  assignment or a plain number or duration, so `1.5`, `KILL`, `bob`, and
  `FOO` in `env -u FOO git push` take git out of command position.
  `_normalize_ops` (lines 96-116) does not split at a backtick; its
  backtick form joins only a backtick-newline, so the token reads `` `git ``
  or `` OUT=`git ``. Lines 203-205 stop at the first word after git's
  options, so `subtree` reads as a subcommand that is not a push. Line 294
  compares the token to the literal `gh`, while git tokens go through
  `_is_git_token` (lines 172-179). Running the hook's detection functions
  on the current code confirms each form above is missed, and the
  `/usr/bin/gh` and `gh.exe` forms are not refused either.
  Remediation: At line 162, treat an unrecognized word as transparent when
  a wrapper word from line 153 appears earlier in the same statement. In
  `_normalize_ops`, after any continuation join, pad a backtick as a
  statement boundary, as `(` already is. At lines 203-205, read `subtree`
  followed by `push` as a push. At line 294, match gh by basename,
  case-insensitively, as `_is_git_token` does for git. Add each form as a
  deny case in tests/test-pre-push-hook.sh.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134

[NOTE] hooks/pre-push-codereview.sh:395 -- The hook judges the repository at
its own working directory, so a push aimed at another directory is judged
against the wrong repository, or not judged at all when the hook's directory
is not a repository. Confidence: high on the code path; medium on how often
a session is rooted outside the repository.
  Attack vector: A student starts the CLI in a course folder that holds
  several assignment repos. The agent pushes with `git -C assignment1 push`
  or `GIT_DIR=assignment1/.git git push`. The push is first and alone, and
  the hook's directory is not a repository, so line 395 exits 0 and the
  push runs unreviewed. If the CLI's shell keeps its working directory
  across calls, the same follows from the hook's own coaching:
  `cd assignment1` in one call, then `git push` in the next. From inside
  repo A, a push aimed at repo B is decided by A's marker and diff.
  Evidence: line 395 abstains outside a repository. With the real hook,
  `git -C assignment1 push` and `GIT_DIR=assignment1/.git git push` from a
  directory that is not a repository but holds one named `assignment1`
  abstained, while `git push` inside it was denied. The hook reads neither
  the push's `-C`, `--git-dir`, or `GIT_DIR` nor a `cwd` in the payload (one
  appears in the fixture at tests/test-pre-push-hook.sh:551).
  tests/test-pre-push-hook.sh:130-144 pins `git -C /tmp push` from a
  non-repo directory as abstain. SPEC.md lists following `git -C` into
  another repo as deliberately not ported; the non-repo session root and
  the persistent-shell case are not discussed there. Unverified: whether
  the CLI's shell keeps a `cd` across calls, and which directory hooks run
  in.
  Remediation: A detected push from a directory that is not a repository
  can succeed only by targeting a repository elsewhere, so deny there
  instead of abstaining, with a reason to start the CLI inside the
  repository; pushes that would fail anyway lose nothing. Or record this
  under Accepted Risks. Add a validation item that checks the hook's
  directory after a `cd` in an earlier shell call.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134

[NOTE] hooks/pre-push-codereview.sh:345-361 -- The fallback for a changed
payload shape covers keys inside `toolArgs` but not `toolName` or `toolArgs`
themselves, and a payload jq cannot read as one JSON value abstains as well,
so either change opens the gate silently. Confidence: high on the code path;
low on the trigger.
  Attack vector: A CLI release adopts a different hook payload, for example
  the snake_case `tool_name` and `tool_input` keys Claude Code hooks use.
  `.toolName` reads empty and line 349 exits 0 for every call; with only
  `toolArgs` renamed, line 361 scans a null value, finds no command, and
  lines 380-382 exit 0. A payload that is empty or not a single JSON value
  (a relay that does not forward stdin, or text after the JSON) leaves the
  name empty too: the jq call at line 345 prints nothing or fails, and
  `|| TOOL_NAME=""` covers the failure, so line 349 exits 0. Every push
  proceeds. The header states the opposite intent twice: a renamed key
  over-gates (lines 14-16), and a garbled payload fails closed with exit 2
  (line 41).
  Evidence: with the real hook in a scratch repository (diff present, no
  marker), a `tool_name`/`tool_input` payload, a `toolName`/`tool_input`
  payload, an empty stdin, a line that is not JSON, and the documented
  payload followed by trailing text each abstained, where the documented
  payload alone was denied; a BOM-prefixed payload was denied.
  tests/test-pre-push-hook.sh:543-566 covers renamed command keys inside
  `toolArgs`, not a missing `toolName` or `toolArgs` or an unreadable
  payload. hooks/README.md's contract table lists only an unparseable
  `toolArgs` as fail-closed.
  Remediation: Check the payload once with `jq -e 'type == "object"'` and
  exit 2 with a stderr line when stdin is empty or not one JSON object.
  When `.toolName` is absent, as opposed to naming a non-shell tool, or
  `.toolArgs` is absent, scan every string in the whole payload for a push
  instead of exiting 0. Add these shapes as deny or exit-2 cases.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134

[NOTE] hooks/pre-push-codereview.sh:347-360 -- The toolName filter also
admits the CLI's session-input tools (`write_bash`, `write_powershell`),
whose arguments carry keystrokes rather than a command, and the fallback
scan misreads them: `git push{enter}` is not detected, and a session ID
joined in front of the input takes git out of command position.
Confidence: high on the hook's handling of these payloads; low to medium
on the payload shape, which is taken from the CLI's tool descriptions and
was not observed here; low on how often an agent pushes this way.
  Attack vector: The agent has an interactive shell open in an async
  session (it started `bash` or `pwsh` to keep state, or opened a shell in
  a dev container that mounts the repository) and types the push into it
  with `write_bash` (`write_powershell` on Windows), arguments
  `{"sessionId":"main","input":"git push{enter}"}`. Line 348 matches the
  tool name, the arguments have no `command` or `script`, and line 360
  joins every string into `main git push{enter}`. `push{enter}` is not the
  `push` subcommand, `main` before `git` ends the back-walk at line 162
  even when the input ends in a plain newline, and the hook exits 0 at
  lines 380-382. The shell runs the push with no gate check.
  Evidence: with the real hook in a scratch repository (diff present, no
  marker), `write_bash` arguments with input `git push{enter}` abstained for
  session IDs `main` and `1`, input `git push` plus a newline abstained with
  session ID `main`, and `write_powershell` with input `git push{enter}`
  abstained. No test sends a session-input payload, and neither validation
  checklist records these tools' payloads.
  Remediation: When `toolArgs` has an `input` string and no `command` or
  `script`, judge the input alone: turn `{enter}` into a newline and drop
  other `{key}` names before detection, without joining the session ID in.
  Add `write_bash` and `write_powershell` deny cases to
  tests/test-pre-push-hook.sh, and record the session-input tools' real
  payload next to the shell tool's (docs/mac-validation.md item 4,
  docs/windows-validation.md item 3).
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134

[NOTE] hooks/pre-push-codereview.sh:190 -- Detection starts a subshell for
every `git` word in a command, once per walk, so a large write-then-push
command could keep the hook past the 30 s `timeoutSec` on Git Bash for
Windows, and a timeout fails open. Confidence: high on the scaling; low on
reaching the timeout, which was not measured on Windows.
  Attack vector: On Windows, an agent asked to add a Git cheat sheet to a
  course repository and publish it writes the file with a PowerShell
  here-string and puts `git add`, `git commit`, and `git push` in the same
  command. Before the push-first refusal the hook walks the command three
  times (line 226, then lines 250 and 259), and each walk runs
  `$(_stmt_start ...)` at line 190 for every token `_is_git_token` accepts,
  prose words `git` and `Git` included. A 300-line sheet with one such word
  per line costs about 900 subshells. At 35 ms or more per process on Git
  Bash, which was not measured, that exceeds 30 s, the CLI proceeds as if
  allowed (Accepted Risks), and the add, commit, and push run unreviewed.
  Evidence: measured on Linux with the real hook: a 1005-line, 80 KB
  heredoc-plus-push command with 203 `git` words created 635 processes
  under `strace -f` and took about 1.1 s untraced; a lone `git push`
  created 88. `push_is_alone_and_first` walks each form twice (lines 250
  and 259), and `is_git_push` walks all three forms for every command that
  is not a push (lines 225-227). The latency items
  (docs/windows-validation.md item 12, docs/mac-validation.md item 6) time
  a one-line `git push` payload only.
  Remediation: Have `_stmt_start` set a global (for example `_START`) and
  return its status instead of printing it, and call it without `$(...)` at
  line 190, so a walk no longer forks per word; in
  `push_is_alone_and_first`, reuse one walk per form instead of two. Add a
  large-command case (a few hundred lines with a git word on each, then a
  push) to the Windows latency item and expect it to finish well under
  `timeoutSec`.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134

[NOTE] bin/codereview-marker:168 -- The marker hash and the security surface
read only the net diff from the push base, so a file added in one unpushed
commit and removed in a later one is pushed into the remote's history
without any review or scan reading it. Confidence: high on the code path;
medium on the consequence, which needs sensitive content to be committed and
then removed before the push.
  Attack vector: An agent runs `git add -A` and commits, sweeping in a
  credentials file the global ignore does not cover (gitconfig/ignore-global
  lists `.env`, `*.pem`, `*.key`, and `*.secret`, not `credentials.json`,
  `.env.local`, or a service-account key). It notices, runs
  `git rm --cached credentials.json`, commits again, and pushes. If nothing
  else changed, line 186 finds no difference, `uncommitted` prints nothing,
  and the hook prints "nothing to review" and exits 0
  (hooks/pre-push-codereview.sh:462-463). If other changes are present,
  /codereview reviews the net diff and line 168 leaves the file out of
  `surface`, so the security scan, whose history check covers files in its
  scope (copilot/agents/security.agent.md:79-82), never reads it. Either way
  the push uploads both commits and the credential stays in the remote's
  history.
  Evidence: lines 168 and 186-190 diff the base tree against the working
  tree only; neither the hook nor the marker script walks `<base>..HEAD`.
  Reproduced in a scratch repo at this commit: a commit adding `creds.json`
  and a commit removing it gave `hash` exit 2 and empty `surface` and
  `uncommitted` output, and the hook abstained with "nothing to review",
  while `git log --name-only origin/main..HEAD` listed `creds.json`.
  Remediation: Have `surface` also list every path touched by a commit in
  `<base>..HEAD` (`git log --format= --name-only <base>..HEAD`), so the
  scan's history check reaches files that were added and removed in
  between. A push whose commits net to no change cannot get a marker, so
  either record that case under Accepted Risks or deny it at
  hooks/pre-push-codereview.sh:462-463 when a commit in `<base>..HEAD`
  touches any path, with a reason to squash or drop those commits before
  pushing (an empty commit touches no path and still passes).
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134

[NOTE] bin/codereview-marker:186-190 -- A repository's committed
`.gitmodules` can set `ignore = all` for a submodule, which hides that
submodule's pointer changes from every diff the marker script runs. A push
that only moves the pointer reads as nothing to review, and a marker written
before the pointer moved still matches after it. Confidence: high on the
code path; low on the consequence, since it needs a submodule with that
setting.
  Attack vector: A project vendors a library as a submodule and sets
  `ignore = all` in `.gitmodules` to quiet `git status`. The agent runs
  `git submodule update --remote`, commits the new pointer, and pushes.
  `git diff <base>` at line 186 shows no difference, the hook exits 0 at
  hooks/pre-push-codereview.sh:462-463, and the push moves the build onto
  submodule code no review saw. With other changes present, the hash at
  line 190 leaves the pointer out, so the marker from a review before the
  bump still allows the push after it.
  Evidence: the `git diff` calls at lines 168, 180, 186, and 190 pass no
  `--ignore-submodules` option, so the repository's setting applies.
  Reproduced in a scratch repo at this commit with a gitlink under
  `.gitmodules` `ignore = all`: after a pointer-only commit, `hash` exited
  2, `surface` was empty, and the hook abstained with "nothing to review",
  while `git diff --ignore-submodules=dirty <base>` showed the pointer
  change.
  Remediation: Pass `--ignore-submodules=dirty` to those four `git diff`
  calls. It shows pointer changes and still ignores a dirty submodule work
  tree; `none` would list a dirty submodule as uncommitted, which the
  superproject cannot commit. Add a marker-suite case that bumps a gitlink
  under `ignore = all` and expects `hash` exit 0 and the path in `surface`.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at 99b8134

[NOTE] bin/codereview-marker:154 -- Plain markdown is left out of the
security surface, so after a repository's first scan no security scan reads
a changed `.md` file, and a full review has no step that checks those files
for secrets. Confidence: high on the code path; low to medium that a
reviewer reading the diff would miss a pasted key.
  Attack vector: A student asks the agent to fix a script and document how
  to run it. The agent copies the working `export OPENAI_API_KEY=sk-...`
  line from the session into README.md's setup section and commits both
  files. The script makes this a full review. Its security scope comes from
  `codereview-marker surface` (copilot/agents/codereview.agent.md:288-293),
  which prints the script but not README.md (lines 143-154 return 1 for
  plain markdown), so the scan never reads the README. The codereview agent
  reads README.md, but its full-review dimensions
  (codereview.agent.md:224-241) do not include secrets; only the light tier
  asks for "accidental secret leaks in prose" (lines 148-150). The push
  publishes the key.
  Evidence: lines 143-154. codereview.agent.md:283-286 sends only a
  repository's first push (no prior scan footer, empty-tree base) to a full
  audit, which "also scans docs for committed secrets". On macOS and
  Windows, whose file systems ignore case, an instruction file spelled
  `agents.md` may also be loaded by the CLI while line 147 treats it as
  plain markdown (unverified; also a CODEREVIEW.md NOTE).
  Remediation: In codereview.agent.md Step 4, apply the light tier's secret
  check to every plain-markdown file in a full review too, or have the
  security scan read the diff's plain-markdown files for its secret
  dimension only, and pin the chosen sentence in tests/lint-skills.sh.
  Status: found 2026-12-06 at 99b8134; last checked 2026-12-06 at 99b8134

[NOTE] tests/test-pre-push-hook.sh:141 -- A committed test string embeds a
real developer home path. Confidence: high.
  Attack vector: none beyond disclosure. The literal
  `git -C /home/<user>/src push`, with the developer's real username in
  place of `<user>`, is detection-fixture data and functionally harmless,
  but it publishes a real username.
  Evidence: line 141.
  Remediation: Replace it with a neutral path such as `/tmp/x`, or record
  it under Accepted Risks with the author-attribution item.
  Status: found 2026-08-04 at d316277; last checked 2026-12-06 at 99b8134

[NOTE] zatpilot.env-install.sh:389-400 -- The hook registration puts the
checkout path into the `bash` command string unquoted, and into the
`powershell` one (line 375) inside single quotes without escaping `'`, so a
checkout path with a space (macOS, Linux) or an apostrophe (Windows)
registers a gate command that cannot start.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0; carried, not re-checked

[NOTE] zatpilot.env-install.sh:264-265 -- On Windows the generated `.cmd`
shims pass their arguments through cmd.exe, which acts on `&`, `|`, `<`,
`>`, and `%` before the helper runs, so `codereview-marker`'s guard on the
repo-controlled scan-commit ref from SECURITY.md's metadata footer comes
too late there.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0; carried, not re-checked

[NOTE] bin/spec-backlog-apply:38 -- The script follows BACKLOG.md when it is
a symlink: `purge-origin` copies the link target's contents into the
repository's BACKLOG.md, and `append` writes through the link.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0; carried, not re-checked

### Coverage

All eight dimensions were applied to the five files. Authentication does not
apply (no auth code in scope), and no dependency manifest is in scope; jq
and git are user-installed system tools.

- Read in full: `hooks/pre-push-codereview.sh`, `bin/codereview-marker`,
  `tests/lint-skills.sh` (it only greps and runs shellcheck),
  `tests/test-codereview-marker.sh`, and `tests/test-pre-push-hook.sh`,
  with the diffs of 54a6509 and 99b8134 for these files.
- Read for context, outside the scope: README.md's gate mechanics, the
  decision table in hooks/README.md, SPEC.md, the codereview agent's tier
  and security-scope steps, and the security agent's secret dimension. The
  hook header and hooks/README.md match the code, except the header's
  "payload garbled" row (payload NOTE); README.md:234-235 claims more for
  tag pushes than the gate checks (named-ref NOTE).
- Reproduced with the real hook and marker script in scratch repositories
  (local bare remote, scratch `XDG_CACHE_HOME`): the tag and named-ref
  pushes, the payload shapes, the non-repository pushes, and the net-zero
  and submodule cases. The marker hash was checked for binary and
  binary-attributed files; it changes with their content, committed or
  not, so no finding. Detection forms were judged by the hook's own
  functions. Timing and process counts were measured on Linux only. No
  suite was run.
- Not verifiable without the live CLI: how hook command fields are executed
  and how exit codes other than 0 and 2 are treated; which directory hooks
  run in after a `cd` in the shell; whether the Windows `powershell` hook
  field forwards stdin to bash (an empty stdin abstains, per the payload
  NOTE); the session-input tools' real payload; whether the CLI loads an
  instruction file whose name differs only in case; and whether
  `gh pr create` pushes an unpushed branch from the CLI's shell, which
  would be a push path with no git token.

Git history checked for secrets: no credential-handling files in scope; the
patch history of the five files from add87c0 to HEAD was scanned for key and
token patterns with no matches.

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
*Prior review (2026-12-06, scope: paths, commit add87c0): review of the 19
non-documentation files changed since 27e5c81 (the push-first and
uncommitted-changes rules, the `gh repo create --push` refusal, Windows
support, the light-tier surface list, and the re-baselined review prompts),
with three post-fix passes over /codefix's hook, marker-script, and suite
changes. It found the prior process-wrapper WARN resolved; its post-fix
passes closed a SIGPIPE NOTE and two continuation-join WARNs (push and
`gh repo create --push` detection) and narrowed a detection WARN to a NOTE.
It left 1 WARN (a tag-only push skipped the gate while uploading the tag's
unpushed commits) and 12 NOTEs.*

<!-- SECURITY_META: {"date":"2026-12-06","commit":"99b813477f126ee9cfcd9929ba0cbd1a0e8e1a52","scope":"paths","scanned_files":["bin/codereview-marker","hooks/pre-push-codereview.sh","tests/lint-skills.sh","tests/test-codereview-marker.sh","tests/test-pre-push-hook.sh"],"block":0,"warn":0,"note":13} -->
