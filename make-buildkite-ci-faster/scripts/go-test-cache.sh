# shellcheck shell=bash
# Copy into the repo as .buildkite/go-test-cache, pair it with the cache.yml in
# reference/patterns.md, and source it from each Go CI script before go test. Call save_go_cache
# as the script's last command, so caches are saved only after the job succeeds.
#
# Go keys a cached test result on the test binary, on the package directory and on the mtimes of
# files the test reads. Hosted jobs check out to a new path with fresh mtimes, so pin both, and keep
# the caches in Buildkite Cache: the hosted cache volume keeps only the last job's copy.
# A package reruns whenever its code, a dependency, or a file or env var its tests read changes.

stable="/tmp/src/${BUILDKITE_PIPELINE_SLUG:-repo}"
mkdir -p "$(dirname "$stable")"
ln -sfn "$PWD" "$stable"
cd "$stable"

# Each tracked file gets the time of the last commit that touched it. Needs full history; on a
# shallow clone, files outside the fetched commits keep their checkout time and their tests rerun.
git log --format='%ct' --name-only --no-renames HEAD |
  awk 'NF==1 && /^[0-9]+$/ {t=$1; next} NF && !seen[$0]++ {print t "\t" $0}' |
  while IFS=$'\t' read -r t f; do
    if [[ -e "$f" ]]; then touch -m -d "@$t" "$f"; fi
  done

# The default branch reruns every test, so cached results only shorten branch and pull request
# feedback.
if [[ "${BUILDKITE_BRANCH:-}" == "${BUILDKITE_PIPELINE_DEFAULT_BRANCH:-main}" && "${BUILDKITE_PULL_REQUEST:-false}" == false ]]; then
  export GOFLAGS="${GOFLAGS:+$GOFLAGS }-count=1"
fi

export GOCACHE=~/.cache/go-build GOMODCACHE=~/.cache/go-mod STATICCHECK_CACHE=~/.cache/staticcheck
# cache restore deletes the target first, which fails on Go's read-only module files.
export GOFLAGS="${GOFLAGS:+$GOFLAGS }-modcacherw"
export GO_CACHE_SHARD="${BUILDKITE_PARALLEL_JOB:-0}"
mkdir -p "$GOCACHE" "$GOMODCACHE" "$STATICCHECK_CACHE"
echo "--- :buildkite: Restore Go caches"
time buildkite-agent cache restore --name go_modules --name go_build

save_go_cache() {
  echo "--- :buildkite: Save Go caches"
  time buildkite-agent cache save --name go_modules --name go_build
}
