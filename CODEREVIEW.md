## Review - 2026-12-06 (commit: 99b8134)

**Summary:** Refresh review of 99b8134 ("gate: a tag push is gated like any
push"), which removes the hook's tag-only skip, its lint and tests, and the
docs that described it. The removal is correct and closes the reproduced
case (a tag on an unpushed commit of the current branch). One WARN, a README
sentence that overstated the coverage, was fixed in one /codefix cycle with
documentation only. Suite 831/831 before and after.

**External reviewers:**
None configured.

**Built-in review:**
`/code-review high`: 5 findings, 5 kept after Step 6 (1 merged into the WARN, 4 as NOTE).

### Findings

[WARN] README.md:234 - The new sentence said a tag push "gets no skip", but the gate judges only the current branch's diff, so a tag on a commit HEAD cannot reach still pushes unreviewed commits (also claude-code, security). Fixed (documentation).
  Evidence: hooks/pre-push-codereview.sh:431 computes `codereview-marker hash` (current branch vs its upstream) whatever refspec the push names. Reproduced: on a clean `main` equal to origin/main, a tag `v1.0` on an unpushed commit of branch `feat`; `git push origin v1.0`, `git push --tags`, and `git push origin feat` each print "nothing to review. Allowed." SPEC.md ("Deliberately not ported") leaves named-ref and `--all` checks out of scope, so the code behavior is the chosen design; the text overstated it.

[NOTE] hooks/pre-push-codereview.sh:392 - Tag pushes now inherit the empty-tree base fallback (claude-code). Medium confidence it matters. From a detached HEAD with origin/HEAD unset, or a branch with no upstream and no origin/<branch>, `resolve_base` (bin/codereview-marker:128) falls back to the empty tree, so a tag push is denied until the whole repo is reviewed. These pushes abstained before.

[NOTE] tests/lint-skills.sh:243 - `hasnt "${HOOK}" 'tag_only|tag-only'` pins only the old identifiers; a skip reintroduced under another name passes the lint (claude-code). The behavior tests in tests/test-pre-push-hook.sh are the real guard.

[NOTE] hooks/README.md:94 - "The push-first check runs before the not-a-repo exit so it cannot carry an earlier statement past it": "it" reads as the push-first check, not the exit (claude-code). Low confidence it misleads.

[NOTE] tests/test-pre-push-hook.sh:891 - The check label "backtick continuation after --tags: not tag-only, denied" names the removed detector (claude-code).

[NOTE] README.md:239, hooks/README.md:91 - The fix points readers to SPEC.md for the out-of-scope decision. SPEC.md is a per-unit working document that the next /spec replaces, so the pointer can go stale; the decision could be stated in README.md itself. Low confidence it matters.

[NOTE] SPEC.md:14 - The push-first criterion still says "for a tag-only push". The criterion holds (`git tag v9 && git push origin v9` is refused, tests/test-pre-push-hook.sh:671), but the phrase now names a removed concept. Left as is; criteria are not reworded outside /spec.

[NOTE] bin/codereview-marker:154 - Plain `.md` files are outside the security surface, and a full review checks prose for secrets only in the light tier, so a key pasted into README.md alongside a code change has no check (security).

[NOTE] Other security NOTEs as recorded in SECURITY.md: missed push spellings now include `git subtree push`; empty, non-JSON, or trailing-garbage hook input passes silently although the header (line 41) says a garbled payload fails closed; the carried wrapper/backtick/gh-path gaps, not-a-repo `git -C` abstain, renamed payload keys, `write_bash`/`write_powershell`, per-word process cost, net-diff-only surface, submodule `ignore = all`, home path in a test string, and three NOTEs in installer and spec-backlog-apply files. Resolved by 99b8134: the tag-only skip WARN and the `v2`-branch-read-as-tag NOTE.

### Fixes Applied

- [WARN] README.md:234 - The Mechanics bullet now adds that the gate judges only the current branch's diff against its upstream, so a push naming another branch, or a tag on a commit the current branch does not contain, is not checked (named-ref checks deliberately out of scope). (also claude-code, security)
- [WARN] hooks/README.md:87 - New "What the diff covers" paragraph in the Decision contract section states the same limit. No hook code changed.

### Accepted Risks

None.

---
*Prior review (2026-12-06): full review of e86ecaf..add87c0 (push-first rule, uncommitted-changes check, gh repo create --push refusal, Windows forms, review-prompt re-baseline); six WARNs fixed over three /codefix cycles, one WARN (tag-only skip) held for a user decision and resolved by 99b8134; suite 828/828.*

<!-- REVIEW_META: {"date":"2026-12-06","commit":"99b8134","reviewed_up_to":"99b813477f126ee9cfcd9929ba0cbd1a0e8e1a52","base":"origin/main","tier":"refresh","block":0,"warn":1,"note":8,"diff_hash":"dbe00a6d829900b1","tests_pass":831,"tests_fail":0} -->
