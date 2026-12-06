## Spec - 2026-12-06 - Refresh from zat.env v1.5 and v1.6

**Goal:** Bring the zat.env changes that matter for a teaching harness into
zatpilot.env before the next course cohort: close the pre-push gate gaps a
student's ordinary workflow hits, re-baseline the review prompts on current
model guidance, and tighten which diffs skip the full review, without adding
machinery the course does not need.

### Acceptance Criteria

- [x] A command in which any statement precedes a push, or that contains
  more than one push, is denied with a reason telling the model to run the
  push as its own command. This holds with a matching marker, in a
  directory that is not yet a git repo, and for a tag-only push, and a skip
  marker present at the time is left unconsumed. In particular
  `git add . && git commit -m init && git push -u origin main` in a new
  repo whose files are untracked is denied (today it is allowed as nothing
  to review) (tests/test-pre-push-hook.sh).
- [x] Shell keywords do not hide a push: `if git push; then echo ok; fi`
  and `for r in a b; do git push; done` are detected (both abstain today).
  A push preceded only by full-line comments, transparent prefixes, or `if`
  still counts as the first statement, and statements after it do not
  matter, so a `# push the branch` line followed by `git push -u origin main`,
  `GIT_TRACE=1 git push`, `bash -lc "git push"`, `git push 2>&1 | tail -5`,
  and `if git push; then echo ok; fi` are allowed with a matching marker and
  everything committed.
- [x] After a marker match, a push is denied while any tracked file other
  than the four review output files differs from HEAD, staged or not. The
  reason names the files and says to commit them; once they are committed
  the same marker allows the push. Untracked files and uncommitted review
  output files do not block. If the check itself fails, the hook fails
  closed with exit 2.
- [x] `codereview-marker uncommitted` prints those tracked files one per
  line, prints nothing on a clean tree, compares against the empty tree on
  an unborn branch, and never lists CODEREVIEW.md, SECURITY.md, TESTING.md,
  or SPEC.md (tests/test-codereview-marker.sh).
- [x] `gh repo create ... --push` in command position is denied with a
  reason to create the repo without `--push` and then push in its own
  command. `gh repo create` without `--push`, and text that only mentions
  it (`echo gh repo create --push`), pass through.
- [x] Windows command shapes are judged like their POSIX equivalents: a
  command with CRLF line endings whose first line is `git push` is denied
  without a marker, and `bash.exe -lc "git push"`,
  `pwsh.exe -Command "git push"`, and
  `& "C:\Program Files\Git\bin\bash.exe" -lc "git push"` are detected and
  denied.
- [x] The decision contract in hooks/README.md and in the hook's header
  comment lists each new outcome (statement before a push, a second push,
  uncommitted reviewed changes, `gh repo create --push`), and both match
  the hook's behavior.
- [x] The codereview and security agents no longer tell the model to omit
  findings below a confidence threshold. Each finding states its confidence,
  and an uncertain finding is reported as a NOTE, which never blocks a push
  or goes to /codefix. The lint pins the new rule in both agents.
- [x] The codereview agent's Step 4.5, the security agent's Step 3.5, and
  the architect agent's Step 3.5 re-check passes are gone, and each
  standard they enforced is stated in the step where findings are made.
  /spec's pressure test and /tester design's pre-apply checklist remain.
- [x] No agent or skill file uses capitalized MUST, NEVER, ALWAYS, or ONLY
  as emphasis, enforced by the lint. The /spec proposal's line cap and
  /tester design's greenfield line cap with its percentage arithmetic are
  gone, and the tester agent records an uncertainty it would have asked
  about as a NOTE.
- [ ] The light review tier covers only `.gitignore` and `.md` files that
  do not instruct an agent. A diff touching `requirements.txt`, a
  `.gitconfig`, `AGENTS.md`, `CLAUDE.md`, a `copilot-instructions.md`, a
  `SKILL.md`, an `*.agent.md`, an `*.instructions.md`, or an `*.prompt.md`
  gets a full review. The codereview agent, the /codereview skill, and
  README agree.
- [ ] README's Model choice paragraph and its Reasoning depth row no longer
  present re-check passes as the substitute for effort control, and the
  Philosophy section has a paragraph on re-baselining for each model
  generation and one on bounding a strong model rather than propping it up.
- [x] docs/mac-validation.md and docs/windows-validation.md each have an
  item checking whether a custom agent's `model:` and reasoning-effort
  frontmatter take effect in the live CLI, and which key spelling is
  accepted. No agent file adopts either field in this turn.
- [ ] `bash tests/run-all.sh` passes in full on Linux with shellcheck 0.8
  installed, which today fails on SC2221 and SC2222 in the hook.
- [ ] The junction-and-copy fallback produces a working install on a Windows
  account that may not create symbolic links, and says that re-running is
  required after a pull. (Carried from the 2026-09-21 spec.)
- [ ] The gate denies a real `git push` from the CLI and the two-command
  skip bypass works, confirmed in a session rather than by invoking the
  hook script by hand (docs/windows-validation.md items 9, 10, 11, 15).
  (Carried from the 2026-09-21 spec.)

### Context

**Why these gate changes.** Each gap was reproduced against the hook in a
throwaway repo before this spec. The hook runs once, before the command, so
it sees the repo as it stands at that moment and cannot vouch for anything
an earlier statement does (a commit of untracked files, a `git init`, a cd).
zat.env closed this in v1.6 with the same rule. The marker hashes the base
against the working tree while a push sends only commits, so /codefix's
uncommitted fixes made the marker match while the unfixed commits went out.
Native jq on Windows writes CRLF and Git Bash strips only the final CR from a
command substitution, so a CR glues to a token (`push\r`) on every line but
the last. Deny reasons are the coaching channel to the model; exit 2 stays
reserved for infrastructure failure, as hooks/README.md already says.

**Known cost.** The tokenizer strips quotes, so a command that only mentions
a push after a separator inside a quoted string (a commit message like
`"fix; git push later"`) can now be refused rather than sent to review. The
refusal should say to move such text into a file (`git commit -F <file>`).
zat.env accepted the same trade.

**Deliberately not ported.** zat.env's following of `git -C` into another
repo, its named-ref and `--all` checks, and its shell-quoting parser grew its
hook from about 380 to 967 lines. They defend against spellings a cooperating
model rarely produces, and simplicity matters more here. Also out of scope:
/pr changes (the course does not use /pr), carrying security findings outside
a scoped scan, external reviewers, and session-start hooks.

**Prompt re-baseline (zat.env v1.5).** Anthropic's guidance for Claude Opus 5
and later: a review prompt that says to report only high-confidence issues
makes the model report less, and filtering belongs in a separate step, here
severity. zat.env measured it on 10 diffs that had each passed review with a
real bug that a later commit fixed: confidence reporting caught 9 of 12 bugs
against 7, lost none, and cost about 16% more tokens. Explicit re-check
passes cause over-verification with no quality gain on these models; the
standards they enforced (traced callers, attack-vector paths, severity
rules) move into the finding step rather than disappearing. Current models
follow instructions literally, so leftover emphasis and numeric caps
over-apply. Prompts must earn their keep: every removed line should name the
behavior it no longer needs to change.

**Bound a strong model, don't prop it up.** zat.env's v1.6 lesson from
agent-first repos: a stronger model does more than asked when nothing says
where a step ends. State the shape of what a step writes and the scope of
what it does, rather than adding guards for weaknesses the model no longer
has.

**Light tier.** `requirements.txt`, `CMakeLists.txt`, and gitconfig files
are live configuration, and markdown that instructs an agent is code. A
light review skips tests and the security scan, so it should cover only
plain documentation.

**Constraints.** Tests first for every gate change. hooks/README.md and the
hook change together (AGENTS.md). Everything runs on macOS bash 3.2, Linux,
and Windows Git Bash under the portability rules in AGENTS.md. The two
carried criteria need a live Windows session, which follows this push.

---
*Prior spec (2026-09-21): Windows 11 support, 11 of 13 criteria met; the two
live-session criteria are carried into this spec unchanged.*

<!-- SPEC_META: {"date":"2026-12-06","title":"Refresh from zat.env v1.5 and v1.6","criteria_total":16,"criteria_met":11} -->
