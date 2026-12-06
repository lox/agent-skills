---
name: make-buildkite-ci-faster
description: Makes Buildkite pipelines faster without losing test coverage. Measures where build time goes from real builds, applies hosted-agent fixes (prebuilt CI images, Buildkite Cache, Go test-result reuse, timing-weighted parallel jobs, slow-test fixes), and proves each with before/after builds. Use when asked to speed up Buildkite CI, cut build or PR feedback time, optimise .buildkite/pipeline.yml, or find why Buildkite builds are slow. Not for diagnosing one failing build or for GitHub Actions workflows.
---

# Make Buildkite CI faster

Get each pipeline's PR feedback as short as possible while it still checks everything it checked before. Every claim of a speedup comes from real Buildkite builds, not local timings or estimates.

## Rules that outrank speed

- Never get faster by checking less: no removed or skipped tests, no `soft_fail`, no new automatic retries, no weaker lint. `main` always runs everything, including every test whose result a branch build reused from cache.
- Every parallel job split must run each test exactly once. Print each job's share and check the union equals the full list with no duplicates before pushing.
- Prove the build still fails: plant a failing test and a lint finding in a scratch clone, run the CI script, and confirm both go red, including on a run where cached results are reused. Revert the plant.
- A test that is slow because a wait always runs out its timeout is a bug in the test. Fix the wait so it watches the right signal; the check gets stronger, not weaker.
- Pruning tests is a separate job. Do it only when the user asks, as its own PR.

## Workflow

1. Baseline from real builds (see Measuring). Find the critical path and split each of its jobs into agent wait, setup and running.
2. Read the critical-path logs with per-line timestamps and list every gap of 2 s or more. Each gap is an install, a compile, a cache miss or a wait.
3. Fix the biggest bucket first, using the levers below. Profile tests locally (`go test -json`, timed e2e scripts) before changing them.
4. Push to an experiment branch (`ci-speed-exp`). Measure the first build (cold caches) and then an empty-commit rebuild (warm caches) with `git commit --allow-empty`. Pushing is simpler than creating builds through the API, which may need approval.
5. Report before (p50 and p90 of recent branch builds) against after (cold and warm), per pipeline, plus what you did not measure. Then offer one squashed PR per repo with that table.

## Measuring

Use whichever Buildkite access you have: the REST API with a read-only token (`BUILDKITE_API_TOKEN`), or a Buildkite MCP server.

- Build durations are `created_at` → `finished_at`. Compare branch builds with branch builds: `main` builds often also deploy, and experiment branches never do. Skip release branches.
- Per job, wait is `runnable_at` → `started_at` and run is `started_at` → `finished_at`. The REST list-builds response embeds jobs with these fields; the MCP `list_jobs` tool omits them, so call `get_job` per job.
- Log timestamps make setup sections and gaps visible. The MCP `read_logs` tool returns one timestamp per line (entries `{ c, ts }`); the REST job `log` endpoint returns only `header_times`, one per `---`/`~~~`/`+++` section, which still shows how long each section took.
- The pipeline settings show the uploaded steps; the cluster queue shows the hosted instance shape (CPU count decides how much one job can parallelise).

Read `reference/measuring.md` for ready snippets that print p50/p90 build times, per-job wait and run times, and log gaps.

## What usually costs time on hosted agents

Fixed overhead is about 15 s per build: the `buildkite-agent pipeline upload` job (5–6 s wait plus 2 s run), then a second 5–10 s agent wait. Accept it; inlining the steps loses versioned YAML and `if_changed`. Every extra parallel job also pays its own 5–10 s wait, so split only work that takes much longer than that.

Levers, roughly in order of payoff. Read `reference/patterns.md` for the YAML and scripts behind each.

- Tool installs every job (`npm i -g`, `apt-get install`, docker plugin `always-pull`): bake them into a CI image kept in the cluster's hosted registry (`$BUILDKITE_HOSTED_REGISTRY_URL`, no login needed). Copy `scripts/in-ci-image.sh`. One pull takes under a second.
- `go run tool@version` compiles the tool on every build: install a prebuilt binary through mise instead (staticcheck v0.7.0 is mise version `2026.1`). Use the `mise` plugin with `install_args` for only the tools a step needs.
- mise reinstalling tools: the hosted image sets `MISE_DATA_DIR=/mise`, which is not on the cache volume. Attach a volume with pipeline `cache:` and set pipeline `env: MISE_DATA_DIR: /cache/bkcache/mise`. Set it even with the `mise` plugin: the plugin moves to the volume only when `MISE_DATA_DIR` is unset, and the hosted image sets it. Check the next log no longer shows `installing`.
- Lost caches: a hosted cache volume keeps only the copy from whichever successful job finishes last, so parallel jobs (an image build, a lint job) throw away the test job's build and test caches. Keep the volume for tool installs, which every job writes identically, and put per-job caches in Buildkite Cache (`.buildkite/cache.yml`, `buildkite-agent cache restore` / `save`) keyed by step and shard with a fallback to the newest entry. Expect 2–4 s per restore or save.
- Go never reports `(cached)` on hosted agents, because each job checks out to a new path with fresh file times. Copy `scripts/go-test-cache.sh` into the repo as `.buildkite/go-test-cache` and source it: it pins the path, restores each file's commit time, restores and saves the Go caches, and forces `-count=1` on `main`. Debug misses with `GODEBUG=gocachetest=1`.
- One serial test job on a small instance (2 vCPU): split it with `parallelism: N`, assigning packages or scripts longest-first to the least-loaded job by a checked-in table of measured seconds. An unlisted item gets a default weight and still runs in exactly one job.
- Expensive shared setup repeated per test (compiling an engine, starting a browser, replaying migrations): share one instance the way production does, for example `sync.OnceValues`, and keep each test's own state fresh.
- Docs-only or unrelated changes running everything: step `if_changed` on PR builds only, with a second keyed step that runs on `main`. Always include `.buildkite/**` and lockfiles in the patterns.
- Superseded branch builds: turn on Cancel Intermediate Builds with branch filter `!main`.

## Gotchas

- A cold first build is slower than before (85–105 s in past runs) while it seeds images and caches. Judge the change on warm builds and say so.
- An empty-commit rebuild is the best case. A PR that changes code reruns the packages it affects; say you did not measure one if you did not.
- `buildkite-agent cache restore` deletes each target before extracting, and Go's module cache is read-only, so set `GOFLAGS=-modcacherw`.
- A Buildkite Cache entry is written once per key; include `BUILDKITE_COMMIT` as the last key part and put `fallback_limit: true` on the part before it, or the cache never refreshes. Give every step that uses `agent: step` a `key`; without one the step ID changes every build and nothing restores.
- Buildkite Cache entries expire three days after they are saved or last restored by an exact key, and fallback restores do not extend that. A pipeline idle for three days starts cold.
- Go's test cache trusts the size and mtime of files a test opens inside the module, and ignores anything outside it (network, databases, files elsewhere). Two versions of a file committed in the same second with the same size also look identical. A branch build can therefore replay a pass that a fresh run would fail; `main` rerunning everything is what catches it, so keep that.
- Substring filters for e2e script names select too much (`lend` also matches `multi-lend`). Shard on exact file names.
- Scripts that bind fixed ports cannot run concurrently inside one job; give each one its own job instead.
- Branch builds can write cache entries and images that `main` reads, and so can every other pipeline in the cluster. Every branch also shares the pipeline's volume of mise executables. That is fine only when everything building in the cluster is trusted (no fork PR builds or less-trusted pipelines). Otherwise keep untrusted builds off tool volumes, set a cache registry policy, keep trusted images in their own cluster (the policy covers neither), and say so in the PR.
