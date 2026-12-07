# Hooks

One hook: the pre-push code review gate. It is the system's single hard
enforcement point, so its mechanics are documented here in full.

## pre-push-codereview.sh

A `preToolUse` hook for the Copilot CLI. Registered by the installer, which
writes `~/.copilot/hooks/zatpilot-env.json` pointing at this script with an
absolute path:

```json
{
  "version": 1,
  "hooks": {
    "preToolUse": [
      {
        "type": "command",
        "bash": "/absolute/path/to/zatpilot.env/hooks/pre-push-codereview.sh",
        "timeoutSec": 30
      }
    ]
  }
}
```

No matcher is set. The script self-filters on `toolName`, so a wrong or
renamed matcher key can never cause a silent bypass; the worst case is the
script running (and instantly exiting) for non-shell tools.

### Windows registration

Hook commands are selected by platform and do not fall back to each other:
a `bash` entry runs on macOS and Linux only, a `powershell` entry on Windows
only. A Windows machine registered with the JSON above would have no gate at
all, and nothing would say so. The installer therefore writes both fields
there, with the powershell one re-entering bash:

```json
{
  "type": "command",
  "bash": "C:/path/to/zatpilot.env/hooks/pre-push-codereview.sh",
  "powershell": "& 'C:/Program Files/Git/bin/bash.exe' 'C:/path/to/zatpilot.env/hooks/pre-push-codereview.sh'",
  "timeoutSec": 30
}
```

Two Windows details matter for the wire format. The shell tool is named
`powershell`, which the `*shell*` branch of the toolName filter matches. And
the command the model runs is PowerShell, so a POSIX command arrives wrapped
(`bash -lc "git push"`); the tokenizer strips quotes and treats interpreter
names as transparent prefixes so the wrapped form still gates. Verify both
against the live CLI with docs/windows-validation.md items 2 and 3.

### Wire format

The CLI sends a JSON payload on stdin: `toolName` (e.g. `bash`) and
`toolArgs`, a JSON-encoded string containing the tool input (parsed twice;
an object form is tolerated). The hook answers on stdout with
`{"permissionDecision": "allow"|"deny", "permissionDecisionReason": "..."}`
and exit 0. No output with exit 0 abstains (normal permission handling
applies). Exit 2 is an unconditional deny, reserved for infrastructure
failure.

### Decision contract

| Situation | Decision |
|-----------|----------|
| toolName is not a shell tool | abstain (silent exit 0) |
| `gh repo create ... --push` | deny JSON; reason says to create without `--push`, then push |
| Command is not a git push | abstain |
| A statement before the push, or a second push in the command | deny JSON; reason says to run the push on its own; skip marker left in place |
| Not inside a git repository | abstain (not our concern) |
| Skip marker present | allow JSON; marker consumed |
| Empty diff vs base, but tracked files differ from HEAD (uncommitted edits undo commits) | deny JSON listing the files; reason says to commit or stash them |
| Nothing to review (empty diff vs base) | abstain, note on stderr |
| Marker matches, but tracked files differ from HEAD | deny JSON listing the files; reason says to commit them |
| Marker matches current diff hash, all committed | allow JSON; marker kept |
| No valid marker | deny JSON; reason instructs running /codereview |
| jq missing, marker tooling broken, toolArgs unparseable | stderr + exit 2 (fail closed) |

The rows run in this order. Each deny reason is shown to the model and is the
coaching channel. The no-marker reason instructs running /codereview
immediately, forbids offering the bypass, and states the bypass form
(codereview-skip, then git push, as two separate commands).

**What the diff covers.** Every row judges the current branch's diff against
its upstream, whatever refspec the push names. A tag push gets no skip, but a
push that names another branch, or a tag on a commit the current branch does
not contain, is not checked. Named-ref checks are deferred
(`push-gate-named-refs` in BACKLOG.md).

**Why a push must run alone.** The hook runs once, before the command, so it
judges the repo as it stands when the command starts. In
`git add . && git commit -m init && git push` the files are not committed yet,
so in a new repo the diff reads as nothing to review and the commit exists by
the time the push runs. The same holds for a merge, an edit plus
`git commit -a`, a cd into another repo, or a `git init`. Full-line comments
are not statements, and statements after the push cannot change what it
sends, so both are fine. The push-first check runs before the not-a-repo exit,
so that exit cannot let an earlier statement through. The cost:
the tokenizer strips quotes, so a command that only mentions a push after a
separator in quoted text (`git commit -m "fix; git push later"`) is refused
rather than reviewed. The reason says to move such text into a file.

**Why committed changes matter.** The marker hashes the base against the
working tree, but a push sends only commits. The codefix agent leaves its
fixes uncommitted, so without this check a matching marker let the unfixed
commits go out. After a match the hook runs `codereview-marker uncommitted`
(tracked files that differ from HEAD, review output files excluded; untracked
files are neither hashed nor pushed) and fails closed if that call fails.
Committing does not change the hash, so the same marker then allows the push.
The nothing-to-review exit runs the same check: when uncommitted edits undo a
commit, the working tree matches the base while the push still sends that
commit, so the hook refuses until the edits are committed or stashed.

**Windows command shapes.** Native jq on Windows writes CRLF, and Git Bash
strips only the final CR of a command substitution, so the hook removes every
CR before tokenizing; otherwise a push on any line but the last read as
`push\r` and passed. Drive-letter paths (`C:\Program`, the first half of a
quoted path with a space) are transparent prefixes like POSIX absolute paths,
so `& "C:\Program Files\Git\bin\bash.exe" -lc "git push"` is detected.

### Marker flow

```
/codereview passes cleanly
  -> codereview agent (verify mode) runs `codereview-marker write`
  -> marker file holds a 16-hex hash of the diff vs the push base
       (excluding CODEREVIEW.md, SECURITY.md, TESTING.md, SPEC.md)
git push attempted
  -> hook recomputes the hash via the same script
  -> match, reviewed changes uncommitted: deny until they are committed
  -> match: allow (marker kept; a failed network push needs no re-review)
  -> mismatch or missing: deny with instructions
codereview-skip
  -> writes a one-shot skip marker; the next push consumes it
```

The marker is content-addressed: it survives commits that do not change the
diff against the base, and it is invalidated the moment any reviewed byte
changes. Markers live in
`${XDG_CACHE_HOME:-~/.cache}/copilot-codereview/` (mode 0700).

### Known caveats of the hook runtime

- **Timeouts fail open.** If the hook exceeds `timeoutSec`, the CLI proceeds
  as if the hook allowed. The script does no network work and one diff-hash
  computation, so it stays far under 30 seconds; an enormous first-push diff
  is the slow case worth watching (docs/mac-validation.md item 6).
- **Consecutive-deny override.** After 8 consecutive deny decisions the CLI
  overrides the hook and ends the turn. The deny reason routes the model to
  /codereview on the first block, so a compliant session never approaches
  the limit. Observed behavior at the limit is a Mac validation item.
- **Sandboxing.** If a local sandbox restricts writes, the marker write from
  the codereview agent (to `~/.cache`) may need approval. Validation item.
- **Marker directory permissions on Windows.** `chmod 700` through MSYS does
  not change the NTFS ACL, so the marker directory reads back as 755 there.
  The installer applies the real restriction with `icacls`, and the marker
  suite asserts the ACL instead of the mode on that platform.

### Manual test recipe

```bash
payload=$(jq -n '{toolName: "bash", toolArgs: ({command: "git push"} | tostring)}')
printf '%s' "${payload}" | bash hooks/pre-push-codereview.sh; echo "exit: $?"
```

Run inside a repo with unpushed changes and no marker: expect a deny JSON on
stdout and exit 0. The full behavior matrix lives in
`tests/test-pre-push-hook.sh`.

## Adding a new hook

1. Add the script here, `chmod +x`, `#!/usr/bin/env bash`, `set -euo pipefail`.
2. Extend the installer's hooks-JSON generation to include it, in both the
   Windows branch (bash plus powershell) and the Unix branch.
3. Document it in this file: event, decision contract, failure semantics.
4. Add lint checks in `tests/lint-skills.sh` for any strings other files
   depend on, and a behavior suite if the hook makes decisions.
5. Check that `zatpilot.env-uninstall.sh` still removes the whole
   registration. It deletes the generated JSON as a file, so a hook added to
   the existing `zatpilot-env.json` needs nothing; a hook given its own file
   needs a removal, or it outlives the uninstall.
6. Re-run the installer on each machine.
