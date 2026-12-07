---
name: pruning-unit-tests
description: "Audits and prunes low-signal, redundant, or implementation-mirroring unit tests while preserving behavioral regression protection. Use when explicitly asked to prune, trim, deduplicate, or clean up unit tests across a repository or package. Not for routine feature test writing or weakening failing checks."
---

# Pruning Unit Tests

Prune low-signal unit tests aggressively. Prefer a smaller suite that protects observable behavior over a larger suite that protects coverage numbers.

## Keep Criteria

Keep a unit test only when all of the following hold:

- It protects a specific observable behavior, invariant, or contract.
- A concrete, credible regression would fail its assertions.
- Its expected results are justified independently of the implementation under test.
- It adds meaningful value beyond other retained tests: a distinct failure mode, an important edge case, or substantially faster, more reliable, or more precise feedback.
- Its assertions remain valid under a behavior-preserving refactor beneath the contract it protects (routine import or setup adjustments do not count).

## Delete Candidates

Remove tests that fall into these categories:

- Tests that mirror implementation logic instead of checking intended behavior.
- Coverage probes with no meaningful failure condition.
- Source, import, or string greps used as a proxy for behavior, unless enforcing an explicit contract.
- Mocks that implement the behavior being asserted.
- Circular expectations computed with the same logic under test.
- Tests whose sole purpose is keeping a test-only export, wrapper, or seam alive.
- Near-duplicates of stronger retained tests with no distinct protection or feedback advantage.
- Development scaffolding that helped sketch an API or implementation but no longer protects a useful contract.

## Workflow

1. **Record the baseline** using existing repository commands: passing/failing status, test count, test runtime, and line/statement coverage where supported. Never delete or weaken a failing test to make the suite green; record pre-existing failures first.
2. **Audit the full unit-test scope**, not just a few easy files. Aim to identify at least 20% worth removing where warranted, without manufacturing deletions to hit a quota—if fewer qualify, explain why. When fanning the audit across subagents is useful and permitted by the host, assign non-overlapping areas and reconcile against the final retained suite so two tests are never both deleted on the assumption that the other remains.
3. **Verify equivalence from source** before deleting. Read both the candidate test and its production owner; when claiming another test supersedes it, read that retained test's inputs, exercised paths, and assertions—similar names or shared line coverage do not prove equivalent protection. If a consequential redundancy claim remains uncertain, plant a temporary representative fault to confirm a retained test catches it (then revert the fault and verify `git diff` is clean of it), or keep the test and note the uncertainty.
4. **Clean up orphaned test scaffolding.** Delete newly unused test-only helpers, fixtures, exports, and seams after checking all callers. Preserve runtime behavior and public APIs; do not widen into a production refactor.
5. **Re-verify and compare coverage.** Rerun the unit suite and relevant integration or E2E suites. Investigate any new failure in retained tests as a possible product bug or broken test assumption. Re-measure coverage under identical flags: investigate drops over 2 percentage points to confirm no behavioral contract lost protection, without treating flat coverage as proof of safety.
6. **Persist test-hygiene guidance.** When the repository has `AGENTS.md` or `AGENT.md` (unless the user asked not to touch docs), merge these rules concisely without duplicating or overwriting existing guidance:
   - Before adding a test, identify the specific behavior, a credible mistake it catches, and an independently justified expected result.
   - Prefer small, fast, reliable tests whose failures pinpoint broken behavior; use integration or E2E tests for interactions isolated tests cannot establish.
   - Do not reproduce implementation logic in assertions or mocks, and protect contracts rather than incidental internal structure.
   - Distinguish temporary development scaffolding from checks worth maintaining, and never delete or weaken a failing test just to pass CI.

## Reporting

Do not produce a per-test scorecard. Make the changes, verify them, and report:

- Tests removed (count and percentage) with grouped reasons, plus notable tests kept and why.
- Test, support, and test-only production lines deleted.
- Verification results, test runtime and coverage before vs. after, and any unresolved uncertainty.
