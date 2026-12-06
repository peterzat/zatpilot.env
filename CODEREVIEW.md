## Review - 2026-12-06 (commit: 867181f)

**Summary:** Light review of origin/main..867181f (7104499 plus 867181f,
"BACKLOG: push-gate-named-refs also records the whole-repo push gap"). The new
commit resolves two NOTEs from the prior review: the BACKLOG entry now names
`--all`, `--mirror`, and `--branches` pushes, and the hook-size comparison is
stated against this repo's hook (503 lines here, 967 in zat.env, both
verified). `codereview-marker surface` is empty (plain markdown only:
BACKLOG.md, README.md, hooks/README.md). No BLOCK or WARN.

**External reviewers:**
Skipped (light review).

**Built-in review:**
Skipped (light review).

### Findings

[NOTE] BACKLOG.md:55-56 - The entry still omits `--tags` and the `:` matching refspec. zat.env's hook treats both as whole-repo pushes (zat.env hooks/pre-push-codereview.sh:590 maps `--tags`, :597 maps `:`/`+:` to `--branches`). `git push --tags` sends every tag, and "a named branch or tag" does not cover it, so once SPEC.md is replaced that gap is recorded nowhere. Medium confidence it matters.
  Suggested fix: add `--tags` (and optionally the `:` refspec) to the entry's description and revisit criteria via `spec-backlog-apply` (delete and re-append).

[NOTE] README.md:235-239, hooks/README.md:88-91 - The user-facing coverage statements name only "a push that names another branch, or a tag", not whole-repo pushes (`--all`, `--mirror`, `--tags`) or `git -C`. The BACKLOG pointer leads to the full list, so a reader can find it. Low confidence it matters.

[NOTE] BACKLOG.md:51-53 - Carried from the prior review, partly resolved: the colon after `**One-line description**` is gone, but the entry still has two blank lines before its heading and none after it, unlike the template (copilot/skills/spec/SKILL.md:183-187) and the other entries. bin/spec-backlog-apply matches on headings, so nothing breaks. Low confidence it matters.

### Fixes Applied

None.

### Accepted Risks

None.

---
*Prior review (2026-12-06): light review of 7104499 (BACKLOG entry for deferred named-ref checks, doc pointers moved from SPEC.md to BACKLOG.md); 0 BLOCK / 0 WARN / 3 NOTE (entry dropped `--all`, template format drift, inexact hook-size figure), two of which 867181f resolves.*

<!-- REVIEW_META: {"date":"2026-12-06","commit":"867181f","reviewed_up_to":"867181fe3b7b5746399003068ce24e2803b34c0d","base":"origin/main","tier":"light","block":0,"warn":0,"note":3,"diff_hash":"a11de406f7acb88b"} -->
