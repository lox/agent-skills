# Pipeline patterns

Working versions of each lever in SKILL.md, taken from pipelines where they were measured. Adapt names and paths; keep the comments that explain why.

## Contents

- Prebuilt CI image in the hosted registry
- mise tools on the cache volume
- Go caches in Buildkite Cache
- Timing-weighted parallel jobs (Go packages, script runners)
- Sharing expensive setup across tests
- Skipping unaffected steps on PRs

## Prebuilt CI image in the hosted registry

`.buildkite/ci.Dockerfile` holds only what every run needs; `scripts/in-ci-image.sh` (copied to `.buildkite/in-ci-image`) builds it once and pulls it after that.

```dockerfile
FROM node:24-trixie
RUN npm install -g bun@1.4
RUN apt-get update -qq \
  && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends chromium xvfb \
  && rm -rf /var/lib/apt/lists/*
ENV CHROME_BIN=/usr/bin/chromium
```

```yaml
steps:
  - label: ":bun: check"
    command: .buildkite/in-ci-image "bun install --frozen-lockfile && bun run check"

  - label: ":chrome: e2e %n"
    parallelism: 5
    command: .buildkite/in-ci-image "bun install --frozen-lockfile && bun run e2e"
    timeout_in_minutes: 15
```

The first build after a Dockerfile change, or the first in a new ISO week, builds and pushes the image (~40 s more). Parallel jobs in that build may each build it; that is harmless, since the tag is the same.

## mise tools on the cache volume

```yaml
agents:
  queue: default

env:
  # The hosted image sets MISE_DATA_DIR=/mise, off the cache volume, so tools reinstall every job.
  # The mise plugin keeps an existing MISE_DATA_DIR, so it must be overridden here.
  MISE_DATA_DIR: /cache/bkcache/mise

# The volume keeps mise and its tools between builds. Per-job caches use Buildkite Cache.
cache: ".buildkite/cache-volume"

steps:
  - label: ":go: Test and lint"
    # The go_build cache key uses the step key. Without one it uses the step ID, which is
    # new every build, so the cache never restores.
    key: check
    plugins:
      - setup-go#v0.1.0: ~
      - mise#v1.1.6:
          install_args: staticcheck
    command: .buildkite/check
```

In `mise.toml`, replace `go run honnef.co/go/tools/cmd/staticcheck@v0.7.0 ./...` with a tool entry `staticcheck = "2026.1"` and the task command `staticcheck ./...`. Check the version mapping with `staticcheck -version`.

## Go caches in Buildkite Cache

`.buildkite/cache.yml`, used by `scripts/go-test-cache.sh`. A new commit misses its exact key and restores the newest entry for the same step and shard, so Go rebuilds and retests only what changed. Drop the staticcheck path if the repo has no staticcheck.

```yaml
caches:
  - name: go_modules
    cache_key:
      - go_modules_v1
      - agent: os
      - agent: arch
        fallback_limit: true
      - checksum: go.sum
    target_paths:
      - ~/.cache/go-mod
  - name: go_build
    cache_key:
      - go_build_v1
      - agent: os
      - agent: arch
      - agent: step
      - env: GO_CACHE_SHARD
        fallback_limit: true
      - env: BUILDKITE_COMMIT
    target_paths:
      - ~/.cache/go-build
      - ~/.cache/staticcheck
```

A CI script then reads:

```bash
#!/usr/bin/env bash
set -euo pipefail
export MISE_AUTO_INSTALL=false
export MISE_TASK_RUN_AUTO_INSTALL=false
source .buildkite/go-test-cache
mise run check
save_go_cache
```

Verify on the second (warm) build: the log shows `→ hit` for both caches and `ok ... (cached)` for unchanged packages.

## Timing-weighted parallel jobs

### Go packages

`.buildkite/test`, run with `parallelism: 2` beside a separate lint and build job. Weights are seconds from `go test -race -json ./...`; re-measure when shards drift apart.

```bash
#!/usr/bin/env bash
set -euo pipefail
source .buildkite/go-test-cache

shard="${BUILDKITE_PARALLEL_JOB:-0}"
shards="${BUILDKITE_PARALLEL_JOB_COUNT:-1}"

# A command substitution, unlike mapfile < <(...), fails the script when go list fails.
all="$(go list ./...)"
if [[ -z "$all" ]]; then echo "go list found no packages" >&2; exit 1; fi
assigned="$(awk <<<"$all" '
  BEGIN {
    # Seconds under -race, from go test -json. Unlisted packages weigh 1.
    w["internal/reviews"] = 16; w["internal/gateway"] = 15; w["internal/upstream"] = 13
  }
  {
    weight = 1
    for (suffix in w) if ($0 ~ ("/" suffix "$")) weight = w[suffix]
    print weight "\t" $0
  }' | sort -k1,1nr -k2 | awk -v shard="$shard" -v shards="$shards" -F'\t' '
  {
    best = 0
    for (i = 1; i < shards; i++) if (load[i] < load[best]) best = i
    load[best] += $1
    if (best == shard) print $2
  }')"
# With no package arguments go test would test only the current directory.
if [[ -z "$assigned" ]]; then echo "No packages assigned to shard $((shard + 1))"; exit 0; fi
mapfile -t packages <<<"$assigned"

echo "--- :go: go test -race (shard $((shard + 1))/$shards: ${#packages[@]} packages)"
go test -race "${packages[@]}"
save_go_cache
```

Check the partition before pushing: print each shard's list with `BUILDKITE_PARALLEL_JOB=0..N-1`, then diff the sorted union against `go list ./... | sort` and confirm no line appears twice.

### A script runner (e2e)

Inside the runner, after it has the list of matching scripts:

```typescript
// Under Buildkite `parallelism`, each job runs its share: longest first, each to the least-loaded
// job, by these seconds. An unlisted script counts as 5 and still runs in exactly one job.
const seconds: Record<string, number> = { 'lend.e2e.ts': 14, 'agent-tabs.e2e.ts': 14, 'frozen-tab.e2e.ts': 11 }
const shard = Number(process.env.BUILDKITE_PARALLEL_JOB ?? 0)
const load = Array<number>(Number(process.env.BUILDKITE_PARALLEL_JOB_COUNT ?? 1)).fill(0)
const scripts = matching
  .toSorted((a, b) => (seconds[b] ?? 5) - (seconds[a] ?? 5) || a.localeCompare(b))
  .filter((script) => {
    const job = load.indexOf(Math.min(...load))
    load[job] += seconds[script] ?? 5
    return job === shard
  })
  .sort()
if (load.length > 1) console.log(`job ${shard + 1} of ${load.length}: ${scripts.join(' ')}`)
```

The printed `job N of M` line lets you check the partition without running the tests.

## Sharing expensive setup across tests

When several tests each build the same costly, stateless object (a compiled Wasm engine took 5 s under `-race`), share one, matching how production holds it:

```go
// Compiling the engine takes seconds under -race. Tests share one, as the gateway does, and still
// get a fresh guest for every Run.
var sharedEngine = sync.OnceValues(func() (*Engine, error) { return New(context.Background()) })

func testEngine(t *testing.T) *Engine {
	e, err := sharedEngine()
	if err != nil {
		t.Fatal(err)
	}
	return e
}
```

Do this only when the object carries no per-test state; read the code that uses it first.

## Skipping unaffected steps on PRs

`if_changed` needs the pipeline uploaded with `buildkite-agent pipeline upload`. Run everything on `main` with a second keyed step:

```yaml
  - label: ":chrome: e2e %n"
    key: e2e-main
    if: build.branch == "main"
    parallelism: 5
    command: .buildkite/in-ci-image "bun install --frozen-lockfile && bun run e2e"

  - label: ":chrome: e2e %n"
    key: e2e-pr
    if: build.branch != "main"
    if_changed:
      - "extension/**"
      - "relay/**"
      - "test/e2e/**"
      - "package.json"
      - "bun.lock"
      - ".buildkite/**"
    parallelism: 5
    command: .buildkite/in-ci-image "bun install --frozen-lockfile && bun run e2e"
```

Prove it on a real PR: a change outside the patterns skips the step, and a change inside them runs it.
