---
name: writing-readmes
description: Writes, rewrites and reviews GitHub repository READMEs. Use when creating a README, shortening a dense one, improving the first-run example or deciding what belongs in linked docs during an update.
---

# Writing READMEs

Help someone landing on the repository decide whether the project fits their problem, see it work and try it. Judge the first screen and the rest separately. A great opening can hide a runbook.

## Decide what stays

Identify the reader and the first useful thing they came to do. Check the current code, examples, releases and docs for how they actually do it. For an internal operations repo, that reader might be the on-call engineer.

Before adding a paragraph, ask **what would a newcomer do differently after reading this?**

- Keep details that change whether they should use it, how to try it safely or how to recognise success. Put a prerequisite or warning before the step it affects.
- Move details for a later task to the guide for that task. Preserve useful instructions, fix relative links and link back to the guide with the action it helps someone take. If the edit is narrowly scoped, suggest larger moves separately.
- Cut claims the example already demonstrates, repeated setup steps and obsolete history. When behaviour changes, replace the old explanation rather than appending an update.

For example, Smolkite's reader needs to know that jobs run in fresh Linux VMs, that the host needs KVM and that jobs must be trusted. Keep the local smoke test and explain why the second job exits 42. Link to “Run a persistent worker” and “Store build archives in Garage” instead of walking every reader through both.

## Show the idea early

Say what someone can do in one plain sentence. Pick one concrete example that makes the interesting part obvious. Write like an engineer explaining it to a colleague. Keep the author's distinctive phrasing where it works.

> Say your tests start a web server on port 3000 and crash before shutting it down. The next job can use port 3000 straight away.

Explain the trick if it helps the reader understand why that works. Answer the strongest objection where it arises. For a browser extension that uses existing logins, show which tabs it can see and when it hands control back before asking anyone to install it.

Choose the demonstration that suits the project. These are alternatives, not headings:

- **CLI:** Show one real invocation, the useful lines of output and what to do next. Leave the flag catalogue to `--help`.
- **Library:** Show the smallest useful call in context and the limitation most likely to surprise a caller. If it replaces a familiar library, explain what someone gains and gives up.
- **App or plugin:** Show the interaction in a screenshot with descriptive alt text, a short transcript or a single line of steps. Skip the feature list if the demonstration says it all.
- **Benchmark or teaching project:** Lead with the question. Give the result, denominator or baseline, and explain what the numbers mean and what they cannot establish. Link to the method or the first source file to read.

## Check the path through it

Prefer one safe, disposable example that works without an account or secrets when the project supports it. Run the documented steps in order from a clean starting point when safe. Compare the result with what the README promises. Flag anything you couldn't verify rather than inventing plausible output.

Read just the opening, headings and examples as they appear on GitHub. Can someone tell what this does, find the first action and recognise a good result? Check links, anchors, images and code blocks, especially after moving text. If the page still feels dense, remove a detour before squeezing more ideas into fewer words.

For a review, point to the passage where the reader gets stuck and suggest the smallest useful cut, move or rewrite. Leave files alone unless asked to edit.
