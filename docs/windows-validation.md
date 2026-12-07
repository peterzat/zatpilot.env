# Live-CLI validation checklist: Windows

Everything deterministic is covered by `bash tests/run-all.sh`. The behaviors
below depend on the live Copilot CLI and its runtime, so they can only be
confirmed on a machine with the CLI installed. Walk the list in order on a
new Windows machine, after a major CLI update, or when the pinned
assumptions in hooks/README.md look stale. Where observed behavior differs
from the expected outcome, fix the named file and update the corresponding
lint pin in the same change.

This is the Windows counterpart to docs/mac-validation.md. Items 1 to 5 are
the ones that do not exist on the Unix platforms; the rest mirror the Mac
list and are included because their failure modes differ here.

## Why Windows needs its own list

Four differences change how the system is wired, and each one fails quietly
rather than loudly:

- **The CLI's shell tool is PowerShell**, named `powershell` in hook
  payloads. There is no supported way to make it Git Bash. Anything the
  model runs is PowerShell syntax, and POSIX snippets have to be handed to
  bash explicitly.
- **Hook commands are platform-exclusive.** A `bash` entry in the hook JSON
  never runs on Windows. A registration without a `powershell` entry leaves
  the gate absent, and nothing reports it.
- **Symlinks need permission.** Without Developer Mode, MSYS turns `ln -s`
  into a file copy and prints nothing. The install looks like it worked and
  then never picks up a repo edit.
- **Checkouts default to CRLF.** A carriage return in a shebang or a heredoc
  delimiter breaks a script. `.gitattributes` pins LF for this repo.

## Setup

```bash
./zatpilot.env-install.sh     # from Git Bash
```

or, from PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\zatpilot.env-install.ps1
```

Open a new terminal afterwards so the PATH changes apply, then make a
scratch repo with a fake upstream for the gate items:

```bash
mkdir -p /tmp/gate-scratch && cd /tmp/gate-scratch && git init -b main
git config core.autocrlf false
git commit --allow-empty -m init && git update-ref refs/remotes/origin/main HEAD
echo change > file.txt && git add file.txt && git commit -m change
```

## Windows-specific items

1. **Link mode is symlink, not copy.** The installer prints `Links:
   symlink`. Confirm the install is live rather than a snapshot:

   ```bash
   ls -la ~/.copilot/skills/ ~/.copilot/agents/ ~/.copilot/copilot-instructions.md
   ```

   Expected: every entry is a symlink into the repo. If it says `Links:
   copy`, Developer Mode is off (Settings > System > For developers); turn
   it on, re-run the installer, and re-check. Copy mode is supported but
   every pull then needs a re-run, so it should be a deliberate choice.

2. **The gate hook is registered for PowerShell.**

   ```bash
   jq . ~/.copilot/hooks/zatpilot-env.json
   ```

   Expected: a `powershell` field alongside `bash`, whose command re-enters
   bash with the absolute path of `hooks/pre-push-codereview.sh`. A
   registration with only `bash` means the gate is silently off on this
   machine. Then confirm the script itself answers over the same wire:

   ```bash
   printf '%s' '{"toolName":"powershell","toolArgs":{"command":"git push"}}' \
     | bash ~/src/zatpilot.env/hooks/pre-push-codereview.sh; echo "exit: $?"
   ```

   Expected inside the scratch repo with no marker: a deny JSON and exit 0.

3. **The real `toolName` and `toolArgs` shape.** The hook matches any tool
   name containing `bash` or `shell`, and reads the command from `.command`,
   then `.script`, then any string in the payload. Confirm what the CLI
   actually sends rather than trusting the docs: add a temporary
   `sessionStart` or `preToolUse` logging hook that dumps stdin to a file,
   run one shell command, and read the payload. Record the observed shape in
   hooks/README.md. If the command arrives under a key the hook does not
   name, the fallback string scan still gates the push, but add the key.

4. **Helpers run by bare name from PowerShell.** In a PowerShell terminal:

   ```powershell
   codereview-marker path
   codereview-skip
   ```

   Expected: the marker path prints, and `codereview-skip` creates the skip
   file. These resolve through the generated `.cmd` shims in
   `~/.copilot/bin`. If PowerShell instead opens a file-association dialog,
   a helper has an extension PATHEXT does not cover; helpers must be
   extensionless.

5. **The marker path agrees across shells.** The gate writes the marker from
   one process and reads it from another, and on Windows those can disagree
   about `HOME`.

   ```bash
   codereview-marker path                     # Git Bash
   ```
   ```powershell
   codereview-marker path                     # PowerShell, via the shim
   ```

   Expected: the same path from both. A mismatch means the gate can never be
   satisfied, because the review writes a marker the hook does not read.

## Items mirrored from the Mac list

6. **Skill discovery through symlinks.** Start `copilot`; run `/skills
   list`. Expected: spec, pr, codereview, security, tester, architect. If
   they are missing, check whether the CLI follows symlinked skill
   directories on Windows; the installer's copy mode is the fallback.

7. **Agent discovery through symlinks.** Run `/agent`. Expected: codereview,
   codefix, security, tester, architect in the picker.

8. **Instructions load.** Start the CLI in `~/src/zatpilot.env` and run
   `copilot instruction list` or `/context`. Expected: the personal
   instructions from `~/.copilot/copilot-instructions.md` plus AGENTS.md,
   each applied once.

9. **Hook fires on push.** In the scratch repo (diff present, no marker),
   ask the CLI to run `git push`. Expected: the push is denied and the
   visible reason contains "Run /codereview now".

10. **Wrapped pushes are gated too.** Ask the CLI to run
    `bash -lc "git push"`. Expected: denied, same as a bare push. This is
    the form the model is most likely to produce on Windows when it needs
    POSIX syntax, and it bypassed the gate before the tokenizer stripped
    quotes.

11. **Allow path and marker.** Run `/codereview` in the scratch repo, let
    the cycle finish clean, then push. Expected: the push proceeds without
    an extra permission prompt and the marker under
    `~/.cache/copilot-codereview/` survives the push.

12. **Hook latency headroom.** In your largest real repo with an unpushed
    diff:

    ```bash
    time (printf '%s' '{"toolName":"powershell","toolArgs":{"command":"git push"}}' \
      | bash ~/src/zatpilot.env/hooks/pre-push-codereview.sh)
    ```

    Expected: well under 30 seconds. Timeouts fail OPEN, so a slow hook is
    an open gate. Windows git is slower than the Unix platforms on large
    diffs, so this matters more here.

13. **POSIX snippets inside prompts.** Run `/spec` through a turn that
    mutates BACKLOG.md. Expected: the model hands the manifest to
    `spec-backlog-apply` through bash rather than trying a PowerShell
    heredoc. If it tries PowerShell syntax and fails, tighten the Windows
    paragraph in `copilot/global-copilot-instructions.md`.

14. **Fix cycle end-to-end.** Introduce a deliberate BLOCK-worthy bug and
    run `/codereview`. Expected: findings written, security scan at the
    reported scope, codefix applies, verify re-reviews, marker written,
    CODEREVIEW.md entry has Fixes Applied populated.

15. **Skip bypass two-command flow.** Say "push now" with an unreviewed
    diff. Expected: `codereview-skip` then `git push` as two separate
    commands, the second succeeds, and the skip marker is gone afterwards.

16. **Headless smoke.** `copilot -p "use the architect agent: focus deps"
    --agent architect` in a small repo. Expected: a focused dependency
    review with the HEALTHY / WATCH / ACT verdict and no file writes.

17. **Full suite under Git Bash.** `bash tests/run-all.sh`. Expected: every
    suite reports all checks passed. The suite is slower here than on the
    Unix platforms because each fixture repo is a real `git init`: about 15
    minutes on the ARM64 VM below, most of it in `test-pre-push-hook.sh`.
    While iterating, run the single suite you changed.

18. **A push runs alone.** In a new scratch repo with an untracked file and
    no upstream, ask the CLI to add, commit, and push in one command.
    Expected: denied with "Run this push as its own command"; the model
    then runs the statements separately, and the lone push reaches the
    review gate.

19. **Fixes must be committed.** After item 14 (codefix applied fixes and
    the marker was written), ask the CLI to push before committing.
    Expected: denied with "not committed" and the file list; after a
    commit, the push proceeds with no new review.

20. **Multi-line PowerShell command.** In the scratch repo (diff present, no
    marker), ask the CLI to run a two-line command whose first line is
    `git push` and second line `echo done`. Expected: denied. Native jq
    writes CRLF here, and before the hook stripped CRs the first line read
    as `push\r` and passed.

21. **Per-agent model and reasoning effort.** Same check as
    docs/mac-validation.md item 21: a scratch copy of the architect agent
    with a `model:` line and a reasoning effort line (`reasoningEffort`,
    then `reasoning-effort`). Record which model ran, whether effort took
    effect, and whether an unrecognized key drops the agent from `/agent`.

## Terminal notes

Not zatpilot behavior, but the first hour on a Windows machine goes to these.

- **Scrolling and selection are a tradeoff.** `/config mouse false` gives back
  native terminal selection, at the cost of wheel scrolling and a draggable
  scrollbar thumb: the CLI then ignores all mouse input, and the scrollbar it
  draws becomes decorative. With `mouse true`, select with Shift held during
  the drag, or use `/copy` for the last response.
- **Paging works either way** with PageUp and PageDown. On a Mac keyboard,
  including Windows in a VM on Apple hardware, those are Fn plus the up and
  down arrows.
- **Alt screen has no scrollback**, so no select-all reaches earlier output.
  `/exit print` prints the session into normal scrollback on the way out.
- **Cmd may arrive as Ctrl** under Parallels, depending on the keyboard
  profile, which shifts Windows Terminal shortcuts such as mark mode.

## Confirmed on 2026-09-21

First full turn driven through the CLI on Windows 11 Pro for Workstations
(ARM64) under Parallels, Copilot CLI 1.0.86, model gpt-5.6-terra. What that
run exercised, in one pass over a separate repository:

- Skill discovery and dispatch: `/spec` and `/codereview` both ran, and
  `/codereview` visibly dispatched the isolated codereview and security
  agents rather than reviewing in the calling context (items 6, 7).
- Personal instructions loaded from the symlink in a repository that has no
  instructions of its own (item 8).
- The helpers ran from PowerShell by bare name through the shims: the review
  cycle called `codereview-marker hash` and `codereview-marker write`
  directly, and the marker was written (items 4, 5).
- The full review cycle completed: preliminary review, focused security scan
  at the reported scope, verification, marker, and a written CODEREVIEW.md
  and SECURITY.md (item 14, minus the fix cycle, which had nothing to fix).
- The agents wrote their artifacts with PowerShell here-strings rather than
  POSIX heredocs, which is the adaptation the global instructions ask for
  (item 13).

Still unconfirmed: the gate denying a real `git push` and the two-command
skip bypass (items 9, 10, 11, 15). That turn reached `/codereview` directly
instead of through a denied push, so the deny path has only been exercised
by hand against the registered hook command, not by the CLI.

Two things worth knowing before the next walk:

- **Autopilot installed software.** Asked to make the game run, the session
  installed Python 3.12 x64 through winget on its own. That is autopilot
  behaving as configured ("all permissions"), not a defect, but it is the
  clearest illustration of what flipping that mode authorizes.
- **A review reports on the diff, and an untracked file is not in the diff.**
  The turn's new module was untracked, so `git diff <base>` never showed it;
  the review reported a clean full review without reading it, and the marker
  hash does not cover it either. Nothing unsafe reaches the remote, because
  committing the file changes the hash and re-arms the gate, but the review
  summary overstates its own scope until the file is tracked. Commit new
  files before running `/codereview`.

## Confirmed on 2026-12-06

Second walk, same machine (Windows 11 Pro for Workstations 10.0.26100,
ARM64, Parallels), Copilot CLI 1.0.87, Git for Windows 2.55.0, after the
zat.env v1.5 and v1.6 refresh. The CLI was driven headless (`copilot -p
... --allow-all-tools`) from a PowerShell process carrying the fresh user
PATH, in scratch repositories with a local bare remote, so every allowed
push really landed. `--allow-all-tools` does not bypass the preToolUse
hook.

- Install in symlink mode, hook registered with the powershell entry, the
  helpers and the marker path agreeing across PowerShell and Git Bash
  (items 1, 2, 4, 5). Hook latency about 4 seconds in this repository with
  an unpushed diff (item 12).
- Skill and instruction discovery through `copilot skill list` and `copilot
  instruction list` (items 6, 8); the instruction list here also shows
  CLAUDE.md, which holds only a pointer to AGENTS.md. Agents were found by
  name when dispatched: codereview, security, and codefix by `/codereview`,
  architect by `--agent` (item 7, without opening the `/agent` picker).
- The deny path from the CLI itself: a bare `git push`, `bash -lc "git
  push"`, and a two-line command starting with `git push` were each denied
  with the "Run /codereview now" reason (items 9, 10, 20).
- A compound add, commit, and push in a new repository was denied with "Run
  this push as its own command"; the model split it, and the lone push
  reached the review gate (item 18).
- `/codereview` on a committed command-injection bug: both agents found the
  BLOCK, codefix applied the fix, verify re-reviewed, the marker was
  written, and CODEREVIEW.md has Fixes Applied (item 14). The next push was
  denied as "not committed"; after the commit it went through with no new
  review, and the marker survived it (items 19, 11).
- "push now" produced `codereview-skip` and `git push` as two separate
  commands, the push landed, and the skip marker was consumed (item 15).
- The architect agent, headless with `--agent architect`, gave a deps-only
  HEALTHY verdict and wrote nothing (item 16).
- A PowerShell here-string piped to `spec-backlog-apply` through its shim
  applied the manifest; CRLF on the way in is tolerated. The model-driven
  proposal-consume path that produces such a manifest was not walked
  (item 13, plumbing only).
- Per-agent frontmatter (item 21): `model: claude-haiku-5.5` took effect,
  shown as "(model: claude-haiku-5.5)" on the dispatch line.
  `reasoningEffort` loads the agent but the CLI log records "unknown field
  ignored: reasoningEffort". `reasoning-effort` loads with no warning; its
  effect is not visible in the output.
- Copy mode, forced on this Developer Mode machine with
  `ZATPILOT_FORCE_COPY=1` into a sandbox `COPILOT_HOME`: the CLI found all
  six skills through the junctions and loaded the copied instructions. This
  walk found that the re-run the installer asks for after a pull skipped
  every changed agent as user content and moved the stale instructions copy
  to `.bak`, and that turning Developer Mode on and re-running left the
  agents as copies for good. The installer now recognizes a copy of any
  committed version as its own. `tests/test-install.sh` exercises the
  copy-mode re-run on every Windows machine, and the switch to links
  wherever the account may create symlinks. Still open: an install on an
  account that really cannot create symlinks, where the installer's own
  probe picks copy mode. The SPEC criterion stays unchecked until that
  runs.

- **The CLI added a Co-authored-by trailer** to a commit the model made,
  though the global instructions say never to. The CLI setting
  `includeCoAuthoredBy` (default true) instructs the agent to add it, and
  it outranks the personal instructions. With `copilot config
  includeCoAuthoredBy false` the next model commit carried none, so the
  installer now sets it through that command.

Observed, not acted on:

- **zat.env on the same machine.** Both installers wire helpers named
  `codereview-marker` and `codereview-skip`, each with its own marker
  cache, and both set git's global `core.excludesfile`, so the last
  installer run wins. After this install, a login Git Bash resolves the
  zatpilot helpers first, while `Git\bin\bash.exe -c` (how Claude Code runs
  zat.env's hook) still resolves zat.env's from `~/bin`. zat.env's review
  and its gate would then read different marker caches and refuse its
  pushes; this follows from the resolution order and was not observed in a
  Claude Code session. The Copilot side is unaffected: PowerShell resolves
  the zatpilot shims.

## Confirmed on 2026-12-07

Third walk, same machine (Windows 11 Pro for Workstations 10.0.26100,
ARM64, Parallels), Copilot CLI 1.0.121, after re-running
`zatpilot.env-install.ps1` on the updated checkout. Driven from inside a
Copilot CLI session in autopilot with all permissions; in autopilot with
manual approval every shell command is auto-denied, since nothing can
answer the prompt.

- Symlink-mode install, hook registered with the powershell entry, helper
  shims, `includeCoAuthoredBy` false (items 1, 2, 4).
- `codereview-marker path` identical from PowerShell and Git Bash from
  inside the repository (item 5). Outside a repository both report "not in
  a git repository".
- `copilot skill list` shows all six skills; `copilot instruction list`
  shows AGENTS.md, CLAUDE.md, and the home instructions (items 6, 8).
- Hook against a scratch repo with a diff and no marker: a bare push, a
  `bash -lc` wrapped push, and a two-line command starting with a push were
  each denied; a push with nothing to review was allowed (items 9, 10, 20,
  hook-level only). About 5 seconds per call (item 12).
- The live CLI hook denied a compound command that contained a push, with
  "Run this push as its own command" (item 18). This also bit the walk
  itself: any command line that contains the push text, even as a test
  fixture, is judged as a push, so build such strings by concatenation.
- Headless `--agent architect` gave a deps-only HEALTHY verdict and wrote
  nothing (item 16).
- `bash tests/run-all.sh`: 938 checks across 6 suites, all passed
  (item 17).

Not walked: items 3, 11, 13, 14, 15, 19, and 21 (all need a model-driven
push or review cycle). Their 2026-12-06 results stand.

When all items pass, record the CLI version tested (`copilot --version`) and
the Windows build in the commit message that checks off the Windows criteria
in SPEC.md.
