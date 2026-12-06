## Security Review - 2026-12-06 (scope: paths)

**Summary:** Path-scoped review of the 19 non-documentation files changed
since the last scan (27e5c81): the push-first and uncommitted-changes rules,
the `gh repo create --push` refusal, Windows support (installer, launcher,
shims, command shapes), the light-tier surface list, and the re-baselined
review prompts. The prior wrapper WARN is resolved and no secret, injection,
or data-exposure issue was found. A post-fix pass over the four files
/codefix changed (uncommitted, on add87c0) found the SIGPIPE NOTE resolved
and the detection WARN's path-qualified git and backslash-continuation forms
now detected; that finding's remaining wrapper forms stay as a NOTE. Two new
NOTEs cover pushed content that the marker's net diff cannot see. A second
post-fix pass over the hook and its suite found the continuation-join WARN
resolved: the git push checks now judge the unjoined, backslash-joined, and
backtick-joined forms and keep the strictest result, so a push after a line
ending in a backslash is refused or gated as at add87c0, and the two
backtick-continuation forms are now gated. A third post-fix pass over the
hook and its suite found the `gh repo create --push` WARN resolved: that
check now judges the same three forms, so a gh push after a line ending in a
backslash is refused as at add87c0, and a backslash or backtick continuation
before `--push` is now refused. It adds two NOTEs: the CLI's session-input
tools can carry a push that the fallback scan misreads, and the per-word
subshells in detection could carry a very large write-then-push command past
the fail-open timeout on Windows.

### Threat model

Unchanged: the gate is a self-discipline control on agent-issued pushes, not
an authentication boundary, with documented outs (`codereview-skip`,
plain-terminal pushes, `codereview-marker write`). Gate findings concern
silent bypass on realistic, non-adversarial input. Findings that need a
hostile repository are bounded by the fact that the review cycle already
runs that repository's tests.

### Findings

[WARN] hooks/pre-push-codereview.sh:475-477 -- A tag-only push skips the
gate even when the tag points at commits the remote does not have, so those
commits are uploaded unreviewed. Confidence: high that the hook abstains;
medium on how often an agent pushes a tag before its branch.
  Attack vector: The user asks the agent to tag the current work and push
  the tag (a submission tag in a course, or a release tag that triggers a
  deploy workflow) before the branch has been reviewed. The agent runs
  `git tag v1.0`, then `git push origin v1.0` on its own, as the push-first
  rule requires. Line 376 matches `v1.0`, the hook exits 0 at line 476
  before the repository and marker checks, and git uploads every commit
  reachable from the tag that the remote lacks. `git push --tags` (line 360)
  does the same for every local tag.
  Evidence: lines 311-389 classify a push from refspec text alone, in each
  normalized form, and the tag-only exit (lines 475-477) runs before the
  repository check (line 481). With the real hook in a scratch repository
  holding one unpushed, unreviewed commit tagged `v1.0`,
  `git push origin v1.0` and `git push --tags` abstained while `git push`
  was denied. The decision contract (header line 32, hooks/README.md)
  justifies the abstain as "no code content", which holds only when the
  tagged commits are already on the remote.
  tests/test-pre-push-hook.sh:297-308 and 437-455 pin abstain for tag
  pushes with an unreviewed diff present, but their fixture repos hold no
  tags, so no case covers a tag on an unpushed commit.
  Remediation: Move the repository check ahead of the tag-only exit (the
  push-first check stays first, which is all the lint pins). Then abstain
  only when the refspecs look tag-only and
  `git rev-list -n 1 <each refspec's source> --not --remotes` prints nothing
  (`--tags` in place of the sources for `git push --tags`); otherwise fall
  through to the skip and marker checks. Update the contract row in the hook
  header and hooks/README.md together, and add a case that tags an unpushed
  commit and expects a deny. This also closes the version-named branch NOTE
  below.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] hooks/pre-push-codereview.sh:162 -- Push detection misses a push
behind a wrapper option that takes a word or decimal argument, a push inside
a backtick command substitution, and `gh repo create --push` when gh is
named by path or with `.exe`. Confidence: high that the hook misses them;
low on how often an agent writes them.
  Attack vector: An agent bounds a slow push with `timeout 1.5 git push` or
  `timeout -s KILL 60 git push`, runs it as another user with
  `sudo -u bob git push`, or captures its output with
  `` OUT=`git push origin main 2>&1` ``. On Windows, in a terminal opened
  before GitHub CLI was put on PATH, it runs
  `& "C:\Program Files\GitHub CLI\gh.exe" repo create hw3 --source=. --push`.
  In each case the hook exits 0 at lines 461-463 (for the gh form, after
  line 455 does not match it) and the push runs with no gate check.
  Evidence: line 162 ends the back-walk at any word that is not an
  assignment or a plain number or duration, so `1.5`, `KILL`, `bob`, and
  `FOO` in `env -u FOO git push` take git out of command position.
  `_normalize_ops` (lines 97-117) does not split at a backtick; its
  backtick form joins only a backtick-newline. So the token reads `` `git ``
  or `` OUT=`git ``. Line 295 compares the token to the literal `gh`, while
  git tokens go through `_is_git_token` (lines 173-180). Running the hook's
  detection functions on the current code confirms each form above is
  missed, and the `/usr/bin/gh` and `gh.exe` forms are not refused either.
  Remediation: At line 162, treat an unrecognized word as transparent when
  a wrapper word from line 154 appears earlier in the same statement. In
  `_normalize_ops`, after any continuation join, pad a backtick as a
  statement boundary, as `(` already is. At line 295, match gh by basename,
  case-insensitively, as `_is_git_token` does for git. Add each form as a
  deny case in tests/test-pre-push-hook.sh.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] hooks/pre-push-codereview.sh:481 -- The hook judges the repository at
its own working directory, so a push aimed at another directory is judged
against the wrong repository, or not judged at all when the hook's directory
is not a repository. Confidence: high on the code path; medium on how often
a session is rooted outside the repository.
  Attack vector: A student starts the CLI in a course folder that holds
  several assignment repos. The agent pushes with `git -C assignment1 push`
  or `GIT_DIR=assignment1/.git git push`. The push is first and alone and is
  not tag-only, and the hook's directory is not a repository, so line 481
  exits 0 and the push runs unreviewed. If the CLI's shell keeps its working
  directory across calls, the same follows from the hook's own coaching:
  `cd assignment1` in one call, then `git push` in the next. From inside
  repo A, a push aimed at repo B is decided by A's marker and diff.
  Evidence: line 481 abstains outside a repository; with the real hook,
  `git -C assignment1 push` from a directory that is not a repository but
  holds one named `assignment1` abstained. The hook reads neither the
  push's `-C`, `--git-dir`, or `GIT_DIR` nor a `cwd` in the payload (one
  appears in the fixture at tests/test-pre-push-hook.sh:543).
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
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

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
  else changed, line 186 finds no difference and the hook prints "nothing
  to review" and exits 0 (hooks/pre-push-codereview.sh:505-506). If other
  changes are present, /codereview reviews the net diff and line 168 leaves
  the file out of `surface`, so the security scan, whose history check
  covers files in its scope (copilot/agents/security.agent.md:82), never
  reads it. Either way the push uploads both commits and the credential
  stays in the remote's history.
  Evidence: lines 168 and 186-190 diff the base tree against the working
  tree only; neither the hook nor the marker script walks `<base>..HEAD`.
  Reproduced in a scratch repo: a commit adding `creds.json` and a commit
  removing it gave `hash` exit 2 and empty `surface` and `uncommitted`
  output, and the hook exited 0 with "nothing to review", while
  `git log --name-only origin/main..HEAD` listed `creds.json`.
  Remediation: Have `surface` also list every path touched by a commit in
  `<base>..HEAD` (`git log --format= --name-only <base>..HEAD`), so the
  scan's history check reaches files that were added and removed in
  between. A push whose commits net to no change cannot get a marker, so
  either record that case under Accepted Risks or deny it at
  hooks/pre-push-codereview.sh:505-506 when a commit in `<base>..HEAD`
  touches any path, with a reason to squash or drop those commits before
  pushing (an empty commit touches no path and still passes).
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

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
  hooks/pre-push-codereview.sh:505-506, and the push moves the build onto
  submodule code no review saw. With other changes present, the hash at
  line 190 leaves the pointer out, so the marker from a review before the
  bump still allows the push after it.
  Evidence: the `git diff` calls at lines 168, 180, 186, and 190 pass no
  `--ignore-submodules` option, so the repository's setting applies.
  Reproduced in a scratch repo with a gitlink under `.gitmodules`
  `ignore = all`: after a pointer-only commit, `hash` exited 2, `surface`
  was empty, and the hook exited 0 with "nothing to review"; without the
  `ignore` line, `hash` exited 0 and `surface` listed the submodule.
  `git diff --ignore-submodules=dirty` overrides the setting and shows the
  change.
  Remediation: Pass `--ignore-submodules=dirty` to those four `git diff`
  calls. It shows pointer changes and still ignores a dirty submodule work
  tree; `none` would list a dirty submodule as uncommitted, which the
  superproject cannot commit. Add a marker-suite case that bumps a gitlink
  under `ignore = all` and expects `hash` exit 0 and the path in `surface`.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] zatpilot.env-install.sh:389-400 -- The hook registration puts the
checkout path into the `bash` command string unquoted, and into the
`powershell` one (line 375) inside single quotes without escaping `'`, so a
checkout path with a space (macOS, Linux) or an apostrophe (Windows)
registers a gate command that cannot start. Confidence: high on the
registration text; low on the consequence, which depends on how the CLI
runs the field and treats a failed command.
  Attack vector: A student clones into `~/Documents/CS 101/zatpilot.env`
  and runs the installer. The `bash` field reads
  `/Users/<u>/Documents/CS 101/zatpilot.env/hooks/pre-push-codereview.sh`.
  If the CLI runs the field as a shell command line, the shell looks for
  `/Users/<u>/Documents/CS` and exits 127 before the hook runs. A Windows
  profile path such as `C:/Users/O'Brien/...` breaks the PowerShell quoting
  the same way. If a failed hook command is treated like a timeout (fail
  open, per hooks/README.md), every push proceeds unreviewed and the
  install output says nothing.
  Evidence: line 389 passes the raw path to `--arg cmd`; line 375 builds
  `& '<bash.exe>' '<path>'` without doubling `'`. tests/test-install.sh
  compares the stored strings (lines 181-187, 194-200) but never runs them,
  and installs only from the checkout's own path.
  Remediation: Wrap the path in single quotes in the `bash` field, escaping
  an embedded `'` as `'\''`, and double `'` inside the PowerShell strings.
  Add an install-test case that installs from a copy of the repo under a
  directory whose name has a space and an apostrophe, runs the registered
  `bash` string through `bash -c` with a push payload in a scratch repo, and
  expects a deny. Add the CLI's handling of a failed hook command to both
  validation checklists.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] hooks/pre-push-codereview.sh:426-447 -- The fallback for a changed
payload shape covers keys inside `toolArgs` but not `toolName` or `toolArgs`
themselves, so a payload that renames either opens the gate silently.
Confidence: high on the code path; low on the trigger.
  Attack vector: A CLI release adopts a different hook payload, for example
  the snake_case `tool_name` and `tool_input` keys Claude Code hooks use.
  `.toolName` reads empty and line 430 exits 0 for every call; with only
  `toolArgs` renamed, line 442 scans a null value and finds no command.
  Either way every push proceeds. The header (lines 14-16) states the
  opposite intent, that a renamed key over-gates.
  Evidence: lines 426-431 and 437-443. With the real hook, a
  `tool_name`/`tool_input` payload and a `toolName`/`tool_input` payload
  carrying `git push` both abstained where the documented shape was
  denied. tests/test-pre-push-hook.sh:535-558 covers renamed command keys
  inside `toolArgs`, not a missing `toolName` or `toolArgs`.
  Remediation: When `.toolName` is absent, as opposed to naming a non-shell
  tool, or `.toolArgs` is absent, scan every string in the whole payload for
  a push instead of exiting 0, and add both shapes as deny cases.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] hooks/pre-push-codereview.sh:428-443 -- The toolName filter also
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
  `{"sessionId":"main","input":"git push{enter}"}`. Line 429 matches the
  tool name, the arguments have no `command` or `script`, and line 441
  joins every string into `main git push{enter}`. `push{enter}` is not the
  `push` subcommand, `main` before `git` ends the back-walk at line 162 even
  when the input ends in a plain newline, and the hook exits 0 at lines
  461-463. The shell runs the push with no gate check.
  Evidence: with the real hook in a scratch repository (diff present, no
  marker), `write_bash` arguments with input `git push{enter}` abstained for
  session IDs `main` and `1` and with `input` as the first key, and
  `write_powershell` abstained the same way. Input `git push` plus a
  newline abstained with session ID `main` and was denied with `1`; input
  `git push origin main{enter}` with session ID `1` was denied. No test
  sends a session-input payload, and neither validation checklist records
  these tools' payloads.
  Remediation: When `toolArgs` has an `input` string and no `command` or
  `script`, judge the input alone: turn `{enter}` into a newline and drop
  other `{key}` names before detection, without joining the session ID in.
  Add `write_bash` and `write_powershell` deny cases to
  tests/test-pre-push-hook.sh, and record the session-input tools' real
  payload next to the shell tool's (docs/mac-validation.md item 4,
  docs/windows-validation.md item 3).
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] hooks/pre-push-codereview.sh:191 -- Detection starts a subshell for
every `git` word in a command, once per walk, so a large write-then-push
command could keep the hook past the 30 s `timeoutSec` on Git Bash for
Windows, and a timeout fails open. Confidence: high on the scaling; low on
reaching the timeout, which was not measured on Windows.
  Attack vector: On Windows, an agent asked to add a Git cheat sheet to a
  course repository and publish it writes the file with a PowerShell
  here-string and puts `git add`, `git commit`, and `git push` in the same
  command. Before the push-first refusal the hook walks the command three
  times (line 227, then lines 251 and 260), and each walk runs
  `$(_stmt_start ...)` at line 191 for every token `_is_git_token` accepts,
  prose words `git` and `Git` included. A 300-line sheet with one such word
  per line costs about 900 subshells. At 35 ms or more per process on Git
  Bash, which was not measured, that exceeds 30 s, the CLI proceeds as if
  allowed (Accepted Risks), and the add, commit, and push run unreviewed.
  Evidence: measured on Linux with the real hook and `strace -f`: a
  1003-line, 68 KB heredoc-plus-push command with about 200 bare `git`
  words created 635 processes in 1.9 s, against 428 in 0.9 s at add87c0; a
  one-line `ls -la` created 25 against 15. The added walks come from judging
  three forms: `push_is_alone_and_first` walks each form twice (lines 251
  and 260), and `is_git_push` walks all three forms for every command that
  is not a push. The latency items (docs/windows-validation.md item 12,
  docs/mac-validation.md item 6) time a one-line `git push` payload only.
  Remediation: Have `_stmt_start` set a global (for example `_START`) and
  return its status instead of printing it, and call it without `$(...)` at
  line 191, so a walk no longer forks per word; in
  `push_is_alone_and_first`, reuse one walk per form instead of two. Add a
  large-command case (a few hundred lines with a git word on each, then a
  push) to the Windows latency item and expect it to finish well under
  `timeoutSec`.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] hooks/pre-push-codereview.sh:376 -- A branch named exactly like a
version tag (`v2`, `v1.2`) is presumed a tag and skips the gate, as does a
`refs/tags/<t>:refs/heads/<b>` refspec. Confidence: high.
  Attack vector: In a repo that keeps a maintenance branch named `v2`, the
  agent runs `git push origin v2` with unreviewed commits on it. Line 376
  classifies the refspec as a tag and the hook exits 0 at line 476. Running
  the detection functions confirms `git push origin v2` and
  `git push origin v1.2` are tag-only. `git push origin
  refs/tags/v1:refs/heads/main`, which moves a branch to a tag's commit,
  matches the `^refs/tags/` arm of the same test and is judged tag-only
  too, though a cooperating agent rarely writes it.
  Evidence: line 376 decides from refspec text alone, and the tag-only exit
  (lines 475-477) runs before the repository check (line 481), so the
  repository is never consulted. The comment at lines 368-372 documents the
  trade-off.
  Remediation: The rev-list check in the tag-push WARN above closes this
  too. Otherwise record it under Accepted Risks.
  Status: found 2026-08-04 at 27e5c81; last checked 2026-12-06 at add87c0

[NOTE] zatpilot.env-install.sh:264-265 -- On Windows the generated `.cmd`
shims pass their arguments through cmd.exe, which acts on `&`, `|`, `<`,
`>`, and `%` before the helper runs, so `codereview-marker`'s guard on the
repo-controlled scan-commit ref from SECURITY.md's metadata footer comes
too late there. Confidence: low.
  Attack vector: A reviewed repository carries a SECURITY.md whose footer
  `commit` value is crafted, such as `x&<command>`. In
  /codereview the codereview agent reads that value
  (copilot/agents/codereview.agent.md:258-262) and, as the global
  instructions direct (copilot/global-copilot-instructions.md:98-101), runs
  `codereview-marker surface "<value>"` from PowerShell by bare name. The
  `.cmd` shim runs under cmd.exe, which splits the line at `&` and runs the
  second command; `list_surface` (bin/codereview-marker:161-167) validates
  the ref only afterwards. Write access to the reviewed repository already
  yields code execution through the tests the review runs, so the added
  capability is small.
  Evidence: the shim body is `"<bash.exe>" "<script>" %*`. The agent
  extracts the footer's `commit` by reading, not with the hex-only sed
  patterns it uses for REVIEW_META (codereview.agent.md:160, 180).
  Unverified: how the CLI's PowerShell quotes arguments for a `.cmd`
  target.
  Remediation: In codereview.agent.md Step 5, extract the commit with a
  hex-only sed pattern, as for REVIEW_META, and pass only that output to
  `codereview-marker surface`.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] bin/spec-backlog-apply:38 -- The script follows BACKLOG.md when it is
a symlink: `purge-origin` copies the link target's contents into the
repository's BACKLOG.md, and `append` writes through the link.
Confidence: low.
  Attack vector: A cloned repository ships BACKLOG.md as a relative symlink
  to a file in the user's home, such as `../../.bashrc`, which often holds
  exported API tokens. `/tester design` pipes `purge-origin: tester design`
  plus appends (copilot/agents/tester.agent.md:513-524). The purge reads
  the target and line 248 moves the result over the link, so BACKLOG.md
  becomes a regular file holding the target's text, which a later commit
  and push publishes. With no purge op, line 270 appends into the target
  itself, and line 121 creates the target when the link dangles. An
  attacker-authored repository already yields code execution through the
  test collection /tester design runs, so the added capability is small.
  Evidence: nothing checks `-L` before the reads and writes at lines
  120-121, 141-155, 197-248, and 270.
  Remediation: Exit 1 with an error when `[[ -L "$BACKLOG" ]]`, before any
  read or write, and add a test case.
  Status: found 2026-12-06 at add87c0; last checked 2026-12-06 at add87c0

[NOTE] tests/test-pre-push-hook.sh:141 -- A committed test string embeds a
real developer home path. Confidence: high.
  Attack vector: none beyond disclosure. The literal
  `git -C /home/<user>/src push`, with the developer's real username in
  place of `<user>`, is detection-fixture data and functionally harmless,
  but it publishes a real username.
  Evidence: line 141.
  Remediation: Replace it with a neutral path such as `/tmp/x`, or record
  it under Accepted Risks with the author-attribution item.
  Status: found 2026-08-04 at d316277; last checked 2026-12-06 at add87c0

### Coverage

All eight dimensions were applied. Authentication does not apply (no auth
code in scope), and no dependency manifest is in scope; jq, git, and Git for
Windows are user-installed system tools.

- Read in full: the hook, `bin/codereview-marker`, `bin/spec-backlog-apply`,
  both installers, `.gitattributes`, the four agent files, the codereview
  skill, the global instructions, `tests/test-install.sh`, and
  `tests/test-pre-push-hook.sh`.
- Read in part: `copilot/skills/spec/SKILL.md` (its diff and the
  shell-bearing plan-adoption and backlog sections), `AGENTS.md` (its diff;
  the rest is development convention), `tests/lint-skills.sh` (its diff and
  every executable construct; it only greps),
  `tests/test-codereview-marker.sh` (cache-directory, permission,
  uncommitted, and surface sections), and `tests/test-spec-backlog-apply.sh`
  (its diff is a path rename).
- Detection claims were checked by running the hook's own detection
  functions on the listed command forms, and the line-487 pipeline was
  reproduced alone; no suite was run.
- Not verifiable without the live CLI: how hook command fields are executed
  and how exit codes other than 0 and 2 are treated; which directory hooks
  run in after a `cd` in the shell; PowerShell's argument quoting for
  `.cmd` targets; and whether `gh pr create` pushes an unpushed branch from
  the CLI's shell, which would be a second push path with no git token.
- Post-fix pass over the uncommitted /codefix changes on add87c0: read in
  full `hooks/pre-push-codereview.sh` and `bin/codereview-marker`; read the
  diffs of `tests/test-codereview-marker.sh` and
  `tests/test-pre-push-hook.sh` with their setup and cleanup code. Detection
  claims were checked by running the hook's detection functions from the
  current code and from add87c0 on the same forms; the list-truncation
  helper was run alone with 3000 names (exit 0); the net-zero and submodule
  cases were reproduced with the real hook and marker script in scratch
  repositories. PowerShell was not available, so its continuation behavior
  is taken from its documented syntax. No suite was run.
- Second post-fix pass over the /codefix changes to
  `hooks/pre-push-codereview.sh` and `tests/test-pre-push-hook.sh`: both
  read in full. Detection claims were checked by running the hook's
  functions from the current code and from add87c0 on the same forms, and
  the gh form with the real hook in a scratch repository. Judging three
  forms costs time: on Linux, a 20-line command beginning with a push took
  0.15 s in the detection functions against 0.05 s at add87c0, far under
  the 30 s `timeoutSec`; Git Bash on Windows, where forks are slower, was
  not timed. A `#` line inside a multi-line quoted string can hide an
  earlier statement from the push-first rule (CODEREVIEW.md NOTE), but only
  with deliberately contrived quoting, which this threat model excludes. No
  suite was run.
- Third post-fix pass over the /codefix changes to
  `hooks/pre-push-codereview.sh` and `tests/test-pre-push-hook.sh`: the
  hook read in full, the suite's diff and its helpers read, and the new gh
  cases checked against the remediation. The gh forms were judged by the
  hook's functions from the current code and from add87c0, and by the real
  hook in a scratch repository with toolName `powershell` (CRLF variant
  included). The tag-only, non-repository, payload-shape, and session-input
  claims were reproduced with the real hook; timing and process counts were
  measured on Linux only. The session-input tools' names and argument keys
  come from the CLI's tool descriptions, not from an observed payload. The
  out-of-scope marker NOTEs cite the hook's nothing-to-review exit as lines
  505-506; it is now at lines 548-549. No suite was run.

Git history checked for secrets: no credential-handling files in scope; the
patch history from 27e5c81 to HEAD was scanned for key and token patterns
with no matches, and none of the three post-fix diffs holds any.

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
*Prior review (2026-08-04, scope: paths, commit 27e5c81): review of the
pre-push hook and its two suites after the same-day full audit. It confirmed
the transparent-prefix and version-branch fixes and reported one WARN
(process wrappers such as `timeout 60` hid a push) and two NOTEs (an exactly
version-named branch presumed a tag; a hardcoded home path in a test
fixture).*

<!-- SECURITY_META: {"date":"2026-12-06","commit":"add87c0b63bcf14f92b14a0f4d510386fb45b6d5","scope":"paths","scanned_files":[".gitattributes","AGENTS.md","bin/codereview-marker","bin/spec-backlog-apply","copilot/agents/architect.agent.md","copilot/agents/codereview.agent.md","copilot/agents/security.agent.md","copilot/agents/tester.agent.md","copilot/global-copilot-instructions.md","copilot/skills/codereview/SKILL.md","copilot/skills/spec/SKILL.md","hooks/pre-push-codereview.sh","tests/lint-skills.sh","tests/test-codereview-marker.sh","tests/test-install.sh","tests/test-pre-push-hook.sh","tests/test-spec-backlog-apply.sh","zatpilot.env-install.ps1","zatpilot.env-install.sh"],"block":0,"warn":1,"note":12} -->
