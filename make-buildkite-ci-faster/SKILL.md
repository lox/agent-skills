---
name: make-buildkite-ci-faster
description: "Optimizes Buildkite CI pipelines for lower median build and PR feedback time without reducing coverage. Use when asked to speed up Buildkite builds, cut CI feedback time, optimize .buildkite/pipeline.yml, add Buildkite caching, parallelize slow steps, or diagnose slow Buildkite pipelines. Not for debugging one failing build or GitHub Actions."
---

# Make Buildkite CI Faster

Cut critical-path Buildkite feedback time using measured build data and Buildkite-native primitives.

## Guardrails

- **Never buy speed by checking less.** Do not delete or skip tests, weaken linters or race checks, add `soft_fail`, or add wildcard `retry.automatic` (`exit_status: "*"`). Restrict automatic retries to transient infra exits such as `-1`, `143`, and `255`.
- **Protect shared-storage trust boundaries.** Pipeline `cache:` volumes (including `MISE_DATA_DIR` binaries), the default cache registry, and `$BUILDKITE_HOSTED_REGISTRY_URL` cross branch or pipeline boundaries: share them only across trusted builds, or enforce cache registry policies (`branch`/`pipeline` scopes and CEL rules) and isolate volumes and images from fork PRs and less-trusted pipelines.

## Workflow

1. **Baseline real builds** via `bk`, Buildkite MCP (`list_jobs` needs `detail_level: "full"` and `links.next` pagination for timestamps), or the REST API. Sample recent `passed` non-default, non-release branch builds so deploy steps do not skew PR times, recording sample count plus p50/p90 `created_at` → `finished_at` (widen the window, or note exact `N` when fewer than 5 builds exist).
2. **Decompose the critical path**, not summed job time: agent wait (`runnable_at` → `started_at`, not `scheduled_at`), `concurrency_wait_time_ms`, setup/plugin/cache sections (`~~~` and `---` in logs), and command runtime (`~~~ Running commands` or `+++` to `finished_at`). Account for ~10–15s `pipeline upload` + handoff overhead and ~5–10s wait per extra job.
3. **Target the top bottleneck** with the levers below and validate locally (`bk pipeline validate` or `BUILDKITE_AGENT_ACCESS_TOKEN=dummy buildkite-agent pipeline upload --dry-run`). Escape runtime job vars as `$$VAR` (e.g. `$$BUILDKITE_PARALLEL_JOB`) in uploaded YAML, or read them in a script, so `pipeline upload` does not expand them empty.
4. **Verify on Buildkite** via a branch push or `bk preflight`. Separate cold cache-seeding runs from warm runs, measure both a warm rebuild and a code-change commit, confirm failure paths still fail, drop temporary commits, and report baseline p50/p90 vs measured results and caveats.

## Optimization Levers

### 1. Pipeline Graph and Wasted Builds

- **Overlap independent work.** Replace broad `wait` barriers with `key:` and `depends_on:`, run fast checks early, and set `cancel_on_build_failing: true` on slow steps.
- **Cancel superseded branch builds.** Enable **Skip/Cancel Intermediate Builds** excluding default and release branches (e.g. `!main`).
- **Scope branch builds with `if_changed`.** Requires `buildkite-agent pipeline upload` with `BUILDKITE_FETCH_DIFF_BASE: "true"`, `.buildkite/**` and lockfiles in patterns, and checking that skipped steps never block required per-step status checks. Gate only feature/PR builds, paired with an unconditional step for default, release, merge-queue (`build.merge_queue.base_branch != null`), and tag (`build.tag != null`) builds—on default-branch pushes `if_changed` diffs against `origin/<default-branch>` and skips steps when `HEAD` matches (skipped steps satisfy `depends_on`).
- **Skip plugins with YAML `if:`.** Shell `if` in `command:` still runs plugin hooks; put `if:` on the step or group and pin plugin versions (`plugin#vX.Y.Z`).

### 2. Caching and Artifacts

- **Buildkite Cache** (`.buildkite/cache.yml` + `buildkite-agent cache restore|save|exec`; zero config on hosted, `BUILDKITE_AGENT_CACHE_STORE_URL` + 3-day bucket expiry on self-hosted): deterministic across parallel jobs.
  - Cache download/compiler caches (`~/.npm`, `GOMODCACHE` with `GOFLAGS=-modcacherw`, `GOCACHE`, `~/.cargo/registry`), not directories wiped by clean installs (`npm ci` deletes `node_modules`).
  - Order `cache_key` coarse-to-fine with `fallback_limit: true` before `checksum`. Names allow only `[A-Za-z0-9_]`; `{ env: VAR }` fails if empty; `{ agent: step }` needs an explicit step `key:` (else per-build `BUILDKITE_STEP_ID` misses); literal `checksum` files and saved `target_paths` must exist.
  - `restore` replaces `target_paths`; run `save` only after populating succeeds (entries write once unless `--force` and expire 3 days after creation or last exact hit). Use `cache exec --name <cache> -- <cmd>` to skip deterministic builds on exact hits, and drop caches slower to transfer than rebuild.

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

- **Hosted Cache Volumes** (`cache:` paths in `pipeline.yml`, `/cache/bkcache`): zero-transfer NVMe forked per job, **last-successful-job-wins**. Use for shared uniform tool dirs (`MISE_DATA_DIR`, Git mirrors) or single-writer pipelines with large (`>100 MB`) caches that are slow to archive; never share across parallel jobs writing divergent caches. New snapshots take ~1–2m to propagate after a cold seed—verify a non-empty mount in logs before counting a build as warm.
- **Build Artifacts** (`artifact_paths` / `artifact download`): pass outputs between steps in one build.

### 3. Prebuilt Environments and Images

- **Linux hosted custom agent images.** Replace per-job `apt-get`, browser, and global CLI installs with top-level or step `image: "${BUILDKITE_HOSTED_REGISTRY_URL}/..."` (not under `agents:`). Images need `bash`, `git`, `ca-certificates`, explicit queue platform (`linux/amd64` or `linux/arm64`), and no `USER`/`UID`/`GID` override; tag by Dockerfile hash + arch and ensure the tag exists before steps run.
- **Prebuilt tool binaries (`mise`, `setup-go`).** Replace `go run tool@ver` with pinned prebuilt tools, pin `version` / `mise-version` to skip `latest` checks, and scope `mise#vX.Y.Z` with `install_args`. With hosted `cache:` volumes, set `env: { MISE_DATA_DIR: /cache/bkcache/mise }`—the hosted image presets `/mise`, which plugins preserve.
- **Go caches on ephemeral checkouts.** Agent-specific `/buildkite/builds/<agent-id>/...` paths invalidate main-module `GOCACHE` unless `-trimpath` is set. Run `go test -trimpath -vet=all -race ./...` instead of separate `go vet ./...` + `go test -race ./...` so the graph compiles once with full vet coverage (plain `go test` runs only a vet subset).
- **Docker layer caching.** Hosted builders cache layers unless `BUILDX_BUILDER=default`; otherwise pass `--cache-from`/`--cache-to` (`mode=max`) and avoid `always-pull: true` on immutable tags.

### 4. Parallelism, Checkout, and Slow Tests

- **Parallelize critical-path bottlenecks (`parallelism: N`).** Split steps whose runtime dwarfs per-job wait + setup, preferring **Test Engine (`bktec`)** where supported. For manual `BUILDKITE_PARALLEL_JOB` / `BUILDKITE_PARALLEL_JOB_COUNT` sharding, schedule longest-first with a positive default weight for unlisted items, fail non-zero on discovery error or zero total tests, skip empty shards only after non-empty discovery (`go test` with no args tests `.`), match exact names, and verify disjoint full coverage across `0..N-1`.
- **Trim multi-second checkouts.** Use Git mirror volumes or `checkout.sparse.paths`, `checkout.skip`, `checkout.lfs: false`, and `checkout.submodules: false` (`checkout.depth` and `checkout.flags` require self-hosted `checkout-override-mode=none` and are ignored on hosted agents).
- **Fix slow tests.** Profile test timings, replace fixed sleeps or expiring timeouts with readiness checks, and share stateless setup once per process while isolating per-test state.
