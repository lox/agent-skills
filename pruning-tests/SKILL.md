---
name: pruning-tests
description: "Audits and prunes low-signal, redundant, or misplaced unit, integration, and E2E tests while preserving behavioral regression protection. Use when explicitly asked to prune, trim, deduplicate, or clean up test suites across a repository or package. Not for routine feature test writing or weakening failing checks."
---

# Pruning Tests

Prune low-signal unit, integration, and E2E tests aggressively. Prefer a smaller, faster suite that protects observable behavior at the cheapest reliable tier over a larger suite that pads test or coverage counts.

## Keep Criteria

Keep a test or assertion only when all of the following hold:

- It protects a specific observable behavior, invariant, or cross-boundary contract.
- A concrete, credible regression would fail its assertions.
- Its expected results are justified independently of the implementation under test.
- It adds meaningful value beyond other retained tests: a distinct failure mode, an important edge case, or substantially faster, more reliable, or more precise feedback.
- It runs at the right tier: integration and E2E tests earn their startup cost only for cross-boundary interactions (wiring, browser/UI behavior, IPC/network protocols, SQL/migrations, auth, process lifecycle) that isolated tests cannot establish.
- Its assertions remain valid under a behavior-preserving refactor beneath the contract it protects (routine import or setup adjustments do not count).

When a test mixes one unique contract assertion with redundant checks, trim the low-signal checks or fold the unique assertion into the owning test rather than dropping its unique protection.

## Delete Candidates

Remove or consolidate tests that fall into these categories:

- Tests that mirror implementation logic instead of checking intended behavior.
- Coverage probes with no meaningful failure condition.
- Source, import, or string greps used as a proxy for behavior, unless enforcing an explicit contract.
- Mocks that implement the behavior being asserted.
- Circular expectations computed with the same logic under test.
- Tests whose sole purpose is keeping a test-only export, wrapper, or seam alive.
- Near-duplicates of stronger retained tests with no distinct protection or feedback advantage.
- Full-stack integration or E2E cases that boot browsers, servers, or databases only to re-check pure logic, validation permutations, or formatting already proven by unit tests.
- Fragmented E2E scripts that cold-start an identical heavy fixture (browser, extension, container, database) for adjacent checks that belong in an existing journey on the same state, or repeated setup assertions (`pair`/`connect`/`login`) that should simply throw as setup helpers.
- Development scaffolding that helped sketch an API or implementation but no longer protects a useful contract.

## Workflow

1. **Record the baseline** using existing repository commands: passing/failing status, test and assertion counts across tiers, suite runtime, and coverage where supported. Never delete or weaken a failing test to make the suite green; record pre-existing failures first.
2. **Audit the requested scope**, not just a few easy files. Aim to identify at least 20% worth removing where warranted, without manufacturing deletions to hit a quota—if fewer qualify, explain why. When fanning the audit across subagents is useful and permitted by the host, assign non-overlapping areas and reconcile against the final retained suite so two tests are never both deleted on the assumption that the other remains.
3. **Verify equivalence from source** before deleting. Read both the candidate test and its production owner; when claiming another test supersedes it, read that retained test's inputs, exercised paths, and assertions—similar names or shared line coverage do not prove equivalent protection. If a consequential redundancy claim remains uncertain, confirm the retained test passes, plant a temporary representative fault to verify it fails, then revert the fault and confirm `git diff` is clean and the test passes again—or keep the test and note the uncertainty.
4. **Clean up orphaned scaffolding and shard weights.** Delete newly unused test-only helpers, fixtures, pages, exports, and seams after checking all callers, and rebalance CI test-sharding tables or `parallelism` counts if E2E/integration runtimes shift materially. Preserve runtime behavior and public APIs; do not widen into a production refactor.
5. **Re-verify and compare coverage.** Rerun unit, integration, and E2E suites. Investigate any new failure in retained tests as a possible product bug or broken test assumption. Re-measure coverage under identical flags: investigate drops over 2 percentage points to confirm no behavioral contract lost protection, without treating flat coverage as proof of safety.
6. **Persist test-hygiene guidance on repo-wide audits.** For repository-wide audits where `AGENTS.md` or `AGENT.md` exists (unless the user asked not to touch docs; skip for narrow single-package/file runs), merge these rules concisely without duplicating or overwriting existing guidance:
   - Before adding a test, identify the specific behavior, a credible mistake it catches, and an independently justified expected result.
   - Prefer small, fast, reliable tests at the lowest tier that proves the behavior; reserve integration and E2E tests for cross-boundary interactions isolated tests cannot establish.
   - Do not reproduce implementation logic in assertions or mocks, and protect contracts rather than incidental internal structure.
   - Distinguish temporary development scaffolding from checks worth maintaining, and never delete or weaken a failing test just to pass CI.

## Reporting

Do not produce a per-test scorecard. Make the changes, verify them, and report:

- Tests/scripts/checks removed (count and percentage per tier) with grouped reasons, plus notable tests kept and why.
- Test, fixture/support, and test-only production lines deleted.
- Verification results, suite runtime (and CI duration where run) and coverage before vs. after, and any unresolved uncertainty.
