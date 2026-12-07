# Tests

Run everything:

```bash
bash tests/run-all.sh
```

The runner executes `lint-skills.sh` first, then every `test-*.sh` in sorted
order, and prints a combined summary. Contract: each suite's LAST output line
is exactly `All N checks passed.` or `N of M checks failed.`; the runner
scrapes those lines and counts a suite with no summary line as failed.

| Suite | Covers |
|-------|--------|
| `lint-skills.sh` | Structural drift guard: frontmatter, builder/verifier tool boundaries, dispatch-mode and marker-authority contracts, META field parity, gate wording alignment, review-prompt rules (findings reported with confidence, no re-check pass, no capitalized emphasis), forbidden strings, BSD/macOS portability, writing style, shellcheck when installed |
| `test-pre-push-hook.sh` | Push detection across command forms (compound, tight-packed, newline, subshell, `git -C`), tag pushes gated like any push, the Copilot decision-JSON contract, wire-format variants including the Windows `powershell` tool and alternate command keys, pushes wrapped for another shell, the push-first rule (a push runs alone and first), uncommitted reviewed changes after a marker match, `gh repo create --push`, Windows CRLF and drive-path shapes, fail-closed paths, PATH-independent marker resolution |
| `test-codereview-marker.sh` | The three base-resolution cases, empty-diff exit 2, hash stability, marker write semantics, the `uncommitted` file list, the `surface` list (agent-instruction markdown in, plain markdown out, option-shaped refs refused), a private cache dir (mode 0700 on POSIX, ACL on Windows), parity with an independent reference computation |
| `test-spec-backlog-apply.sh` | Manifest ops (delete, adopt, purge-origin, append), ACTIVE preservation, MISS semantics, file creation, unterminated-block error. Single-op sections double as the bash 3.2 empty-array regression surface |
| `test-install.sh` | Sandboxed-HOME installer run: links (symlink, or junction and copy where Windows forbids symlinks), generated hooks JSON including the Windows `powershell` entry, `.cmd` shim generation, PATH line, idempotent re-run, backup behavior; `includeCoAuthoredBy` set through `copilot config` (a stub CLI records the call) and a CLI that refuses it; on Windows, a forced copy-mode install whose re-run refreshes stale copies and whose switch to symlinks replaces them |
| `test-uninstall.sh` | Sandboxed-HOME install-then-uninstall: every link, shim, registration, PATH entry, and git global removed while unrelated ones survive; idempotent re-run and a never-installed HOME; `--dry-run` changes nothing; foreign content and the restored `.bak` preserved; a junction install removed without deleting through it into the checkout; on Windows, a forced copy-mode install with a stale copy removed in full; CLI settings left alone, with the undo command in the summary |

Notes:

- Suites are plain bash with a shared hand-rolled pass/fail harness; no
  framework dependency.
- Everything must pass on Linux and macOS. On a Mac, additionally run the
  suites under `/bin/bash` (3.2) to prove the portability guards:
  `for t in tests/test-*.sh; do /bin/bash "$t"; done`
- Runtime behavior that needs the Copilot CLI itself is not testable here;
  see `docs/mac-validation.md`.
