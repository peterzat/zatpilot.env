## Review - 2026-12-06 (commit: 7104499)

**Summary:** Light review of 7104499 ("docs: the deferred named-ref checks
get a BACKLOG entry"), which adds the `push-gate-named-refs` BACKLOG entry,
repoints README.md and hooks/README.md from SPEC.md to it, and rewords the
ambiguous "it" in hooks/README.md's push-first paragraph. Both resolve NOTEs
from the prior review. `codereview-marker surface` is empty (plain markdown
only). Statements checked against the code: the push-first check does run
before the not-a-repo exit (hooks/pre-push-codereview.sh:387-394), and
zat.env's hook is 967 lines today. No BLOCK or WARN.

**External reviewers:**
Skipped (light review).

**Built-in review:**
Skipped (light review).

### Findings

[NOTE] BACKLOG.md:55 - The entry's scope drops `--all`. SPEC.md:108 lists "its named-ref and `--all` checks" as not ported, and the commit moves the durable record of that deferral to BACKLOG.md because the next /spec replaces SPEC.md. The entry covers `-C` and a named branch or tag only, so once SPEC.md is replaced the `--all` (and `--mirror`, `--tags`) gap is recorded nowhere; README.md:235 and hooks/README.md:88 also describe only named refs. Medium confidence it matters.
  Suggested fix: name `--all`/`--mirror` pushes in the entry's description and revisit criteria, via `spec-backlog-apply` (delete and re-append).

[NOTE] BACKLOG.md:52 - Format differs from the template in copilot/skills/spec/SKILL.md:183-187 and the other entries: no blank line after the heading, and `**One-line description:**` carries a colon the template omits. bin/spec-backlog-apply matches on headings only, so nothing breaks. Low confidence it matters.

[NOTE] BACKLOG.md:58 - "grew its hook from about 380 to 967 lines" (copied from SPEC.md:110). zat.env's hook was 344 lines before the push-first rule (b065794) and 400 after it (78c6fa1); the push-first rule and prefix detection, which this repo did port, account for part of the growth. The figure is close enough for its purpose. Low confidence it matters.

### Fixes Applied

None.

### Accepted Risks

None.

---
*Prior review (2026-12-06): refresh review of 99b8134 (tag push gated like any push); one WARN (README overstated tag-push coverage) fixed with documentation in one /codefix cycle, 8 NOTEs, two of which (SPEC.md pointer, ambiguous "it") 7104499 resolves; suite 831/831.*

<!-- REVIEW_META: {"date":"2026-12-06","commit":"7104499","reviewed_up_to":"7104499a073a7851190c327a4c99951b9f8fd53d","base":"origin/main","tier":"light","block":0,"warn":0,"note":3,"diff_hash":"3f4cd20fd04430a5"} -->
