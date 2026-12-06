---
name: make-buildkite-ci-faster
description: "Optimizes Buildkite CI pipelines for lower median build and PR feedback time without reducing coverage. Use when asked to speed up Buildkite builds, cut CI feedback time, optimize .buildkite/pipeline.yml, add Buildkite caching, parallelize slow steps, or diagnose slow Buildkite pipelines. Not for debugging one failing build or GitHub Actions."
---

# Make Buildkite CI Faster

Cut critical-path Buildkite feedback time using measured build history and Buildkite-native primitives, without weakening what CI checks.

## Guardrails

- **Never buy speed by checking less.** Do not delete or skip tests, weaken linters or race checks, add `soft_fail`, or add wildcard `retry.automatic` (`exit_status: "*"`). Restrict automatic retries to transient infrastructure exits such as `-1`, `143`, and `255`.
- **Protect shared-storage trust boundaries.** Pipeline `cache:` volumes (including tool binaries in `MISE_DATA_DIR`), the default Buildkite Cache registry, and `$BUILDKITE_HOSTED_REGISTRY_URL` cross branch or pipeline boundaries. Share mutable volumes, unscoped caches, and mutable image tags only across mutually trusted builds; when fork PRs or less-trusted pipelines share a cluster, enforce cache registry policies (`branch`/`pipeline` scopes and CEL rules) and isolate volumes and images.

## Workflow

1. **Baseline real builds** via `bk`, Buildkite MCP (`list_jobs` needs `detail_level: "full"` and `links.next` pagination for timestamps), or the REST API. Sample recent `passed` non-default, non-release branch builds so deploy steps do not skew PR times; record sample count plus p50 and p90 `created_at` → `finished_at` (widen the window if fewer than 5 match).
2. **Decompose the critical path**, not summed job time: agent wait (`runnable_at` → `started_at`, not `scheduled_at`), `concurrency_wait_time_ms`, setup/plugin/cache sections (`~~~` and `---` in logs), and command runtime (`+++` to `finished_at`). Account for ~10–15s `pipeline upload` + handoff overhead and ~5–10s per-job wait before adding steps or shards.
3. **Target the top bottleneck** with the levers below and validate locally (`bk pipeline validate` or `buildkite-agent pipeline upload --dry-run`). Escape runtime job variables as `$$VAR` (e.g. `$$BUILDKITE_PARALLEL_JOB`) in uploaded `pipeline.yml` files or read them inside a script so `pipeline upload` does not expand them empty.
4. **Verify on Buildkite** via a branch push or `bk preflight`. Separate cold cache-seeding runs from warm runs, measure both a warm rebuild and a code-change commit, confirm failure paths still fail, drop temporary commits, and report baseline p50/p90 vs measured results and caveats.

## Optimization Levers

### 1. Pipeline Graph and Wasted Builds

- **Overlap independent work.** Replace broad `wait` barriers with explicit `key:` and `depends_on:`. Start fast checks early and set `cancel_on_build_failing: true` on slow steps.
- **Cancel superseded branch builds.** Enable pipeline **Skip Intermediate Builds** and **Cancel Intermediate Builds** excluding default and release branches (e.g. `!main`).
- **Scope branch builds with `if_changed`.** Requires `buildkite-agent pipeline upload` with `BUILDKITE_FETCH_DIFF_BASE: "true"` on the upload step so stale `origin/<base>` refs do not widen diffs; include `.buildkite/**` and lockfiles, and confirm skipped steps do not leave required per-step branch-protection checks pending. Gate only feature/PR builds (e.g. `build.branch != "main" && build.branch !~ /^release\// && build.merge_queue.base_branch == null && build.tag == null`, using the pipeline's default and release branches), paired with an unconditional step for default, release, merge-queue, and tag builds: on default-branch pushes `if_changed` diffs against `origin/<default-branch>` and skips steps when `HEAD` matches (skipped steps satisfy `depends_on`).
- **Skip plugin hooks with YAML `if:`.** Shell `if` inside `command:` still runs plugin hooks; put `if:` on the step or wrapping `group`, and pin plugin versions (`plugin#vX.Y.Z`).

### 2. Caching and Artifacts

Keep Buildkite's three mechanisms distinct:

- **Buildkite Cache** (`.buildkite/cache.yml` + `buildkite-agent cache restore` / `save` / `exec`; hosted out of the box, self-hosted via `BUILDKITE_AGENT_CACHE_STORE_URL` with a 3-day bucket expiry): deterministic and safe across parallel jobs.
  - Cache package and compiler caches (`~/.npm`, `~/.pnpm-store`, `GOMODCACHE` with `GOFLAGS=-modcacherw`, `GOCACHE`, `~/.cargo/registry`), not paths wiped by clean installs (`npm ci` deletes `node_modules`).
  - Order `cache_key` coarse-to-fine with `fallback_limit: true` before `checksum`. `name` allows only `[A-Za-z0-9_]`; `{ env: VAR }` fails if empty; `{ agent: step }` requires an explicit step `key:` (else per-build `BUILDKITE_STEP_ID` never hits); literal `checksum` files and saved `target_paths` must exist.
  - `restore` deletes `target_paths` before extracting. Run `save` only after populating `target_paths` succeeds: entries write once per key unless `--force` and expire 3 days after creation or last exact-match restore. Use `cache exec --name <cache> -- <cmd>` to skip deterministic builds on exact `checksum` hits, and drop caches slower to transfer than rebuild.

```yaml
caches:
  - name: npm_cache
    cache_key:
      - v1
      - { agent: os }
      - { agent: arch, fallback_limit: true }
      - { checksum: package-lock.json }
    target_paths:
      - ~/.npm # POSIX npm cache path
```

- **Hosted Cache Volumes** (`cache:` paths in `pipeline.yml`, `/cache/bkcache`): NVMe forked per job, **last-successful-job-wins**. Use for shared uniform tool directories (`MISE_DATA_DIR`, Git mirrors, Bazel repo cache), never divergent per-step caches overwritten by parallel jobs.
- **Build Artifacts** (`artifact_paths` / `buildkite-agent artifact download`): pass build outputs (`dist/`, binaries) to downstream steps in the same build.

### 3. Prebuilt Environments and Images

- **Linux hosted custom agent images.** Move `apt-get`, browsers, and global CLI installs into top-level or step `image: "${BUILDKITE_HOSTED_REGISTRY_URL}/..."` (never under `agents:`). Images need `bash`, `git`, `ca-certificates`, explicit queue platform (`linux/amd64` or `linux/arm64`), and no `USER`/`UID`/`GID` override; tag by Dockerfile hash + arch and ensure the tag exists before steps start.
- **Prebuilt tool binaries (`mise`).** Replace `go run tool@ver` with pinned prebuilt tools and `mise#vX.Y.Z` `install_args`. With hosted `cache:` volumes, explicitly set `env: { MISE_DATA_DIR: /cache/bkcache/mise }` because the hosted image presets `/mise` and the plugin preserves existing `MISE_DATA_DIR`.
- **Docker layer caching.** Hosted builders cache layers unless `BUILDX_BUILDER=default`; with `default` or ephemeral self-hosted BuildKit, pass `--cache-from` and `--cache-to` (`mode=max`) and avoid `always-pull: true` on immutable tags.

### 4. Parallelism, Checkout, and Slow Tests

- **Parallelize critical-path bottlenecks (`parallelism: N`).** Split steps whose runtime far exceeds per-job wait + setup, preferring **Test Engine (`bktec`)** where supported. For manual `BUILDKITE_PARALLEL_JOB` / `BUILDKITE_PARALLEL_JOB_COUNT` sharding, schedule longest-first with a positive default weight for unlisted items, fail non-zero when discovery errors or finds zero total tests, exit cleanly on an empty shard only after non-empty discovery (`go test` with no args tests `.`), match exact names, and verify disjoint full coverage across `0..N-1`.
- **Trim slow Git checkouts** (only when multi-second): use Git mirror volumes, `checkout: { sparse: { paths: [".buildkite/", "dir/"] } }`, `checkout: { skip: true }`, or `checkout: { lfs: false, submodules: false }`. `checkout.depth` and `checkout.flags` require self-hosted `checkout-override-mode=none` and are ignored on hosted agents.
- **Fix slow test waits and setup.** Profile slow suites (`go test -json`, JUnit/Test Engine timings), replace fixed sleeps or expiring timeouts with readiness checks, and share stateless setup once per process while isolating per-test state.
