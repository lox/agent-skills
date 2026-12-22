# agent-skills

Reusable Amp/Codex skills managed with `skillyard`.

## Included Skills

- `adversarial-code-reviewing`: Guidance for skeptical, high-signal code reviews that look for material ship blockers and subtle production risks.
- `audit-your-codebase`: Explicitly requested, read-only audits of the whole codebase, with coverage accounting and evidence-backed simplification findings.
- `auto-review`: Iterative workflow for reviewing a current PR, fixing grounded findings, validating, and re-reviewing until it is ready or blocked.
- `babysitting-prs`: Full branch-to-PR workflow for publication, review feedback, Codex, CI, rebases, merge queues, and optional final merge.
- `check-docs-updated`: Checks repository docs, plans, examples, and runbooks against the actual diff.
- `consulting-librarian`: Non-Amp fallback for emulating repository-librarian research where the host has no native equivalent.
- `drafting-plans`: Guidance for drafting concise engineering plans with clear problems, approaches, scope, delivery slices, and material decisions.
- `general-code-reviewing`: Runs separate ship-risk and simplicity review lenses, then synthesizes grounded findings.
- `go-cli-writing`: Guidance for building and reviewing Go CLIs with Kong, charmbracelet/log, and clean command layout.
- `go-writing`: Guidelines for writing, reviewing, and modernising Go code with version-gated guidance, linting, and toolchain management.
- `handling-codex-reviews`: Codex-specific GitHub PR review loop for waiting on reviews, fixing feedback, resolving threads, and requiring Codex's main-thread thumbs-up.
- `high-performance-zig`: Guidance for writing and reviewing fast Zig systems code with measurement, cache-aware layout, comptime specialization, SIMD fast paths, and allocator discipline.
- `humanizing-text`: Guidance for rewriting AI-sounding text to feel more natural and human.
- `improve-codebase-architecture`: Guidance for finding architecture deepening opportunities, using code hotspots and change coupling when available to prioritize investigation.
- `linear`: Command-line workflows for searching and managing Linear issues.
- `make-buildkite-ci-faster`: Optimizes Buildkite CI pipelines for lower median feedback time using measured critical-path data, caching, custom images, and parallelism without reducing coverage.
- `pruning-tests`: Audits and prunes low-signal, redundant, or misplaced unit, integration, and E2E tests while preserving behavioral regression protection.
- `reading-x-posts`: Read x.com and twitter.com posts through xurl, with Birdclaw as the local cache and research fallback.
- `simplicity-review`: Reviews changes for unnecessary code, speculative generality, avoidable dependencies, and structural complexity.
- `speak-like-lachlan`: Guidance for drafting or rewriting text in Lachlan's written and spoken voice.
- `work-walkthrough`: Final handoff workflow for explaining the problem, changes, impact, UX, examples or local demo, validation, surprises, and next steps.
- `writing-pr-descriptions`: Drafts, checks, and updates concise PR titles and descriptions against the final diff and repository conventions.
- `writing-readmes`: Writes and reviews GitHub READMEs, checks the first-run example, and moves operational detail into linked guides.
- `writing-tests`: Guidance for meaningful tests, evidence-backed expectation changes, safe consolidation, and proportionate verification.

## Attribution

The `improve-codebase-architecture` skill is adapted from Matt Pocock's [`mattpocock/skills`](https://github.com/mattpocock/skills/tree/main/skills/engineering/improve-codebase-architecture) repository. These materials are licensed under MIT. Copyright (c) 2026 Matt Pocock.

Its historical prioritization workflow uses Ben Boyter's [`scc`](https://github.com/boyter/scc) v4 hotspot and change-coupling reports, described in [“Finding the files that need the most attention”](https://boyter.org/posts/sloc-cloc-code-hotspots-finding-files-that-need-attention/).

The `simplicity-review` skill is adapted from Buildkite's [`buildkite/cursor-skills`](https://github.com/buildkite/cursor-skills/tree/main/auto-review/skills/simplicity-review) repository. It combines Cursor's maintainability review with YAGNI guidance adapted from Dietrich Gebert's Ponytail project. These materials are licensed under MIT; the upstream permission notice is included in `simplicity-review/LICENSE`.

## Structure

Each skill lives in its own directory and is centred on a `SKILL.md` file.
Some skills also include helper scripts under `scripts/`.
Some skills also include agent-specific prompt metadata under `agents/`.

## Installation

Use `skillyard` to subscribe Codex and Amp to the published repo:

```bash
skillyard setup
skillyard subscribe github:lox/agent-skills --include '*' --target codex --force
skillyard subscribe github:lox/agent-skills --include '*' --exclude consulting-librarian --target amp --force
```

`mise run install` runs the two `subscribe` commands; rerun it to refresh existing subscriptions before syncing. The `--force` flag is useful when migrating old repo-owned symlinks; omit it if you want `skillyard` to stop instead of replacing unmanaged links.

`consulting-librarian` is excluded from Amp because Amp already provides a native Librarian. It remains upstream as an explicit fallback for hosts without that capability.

Notion and Slack tasks in Amp use its native integrations; neither needs a separate skill.

After the subscription exists, use `skillyard sync github:lox/agent-skills` to reconcile installed links with the current locked source state.

## Linting

This repo uses `mise` to install and run `skills-lint`.

```bash
mise install
mise run lint
```

Linting is configured in `.skills-lint.config.json` and currently scans `./*/SKILL.md`.
