#!/usr/bin/env bash
set -euo pipefail
# Copy into the repo as .buildkite/in-ci-image next to .buildkite/ci.Dockerfile, then use it as a
# step command: .buildkite/in-ci-image "bun install --frozen-lockfile && bun run check"
#
# Runs a shell command in the CI image, building and pushing it to the cluster's hosted registry
# when missing. The tag changes with the Dockerfile and every ISO week, so OS and browser updates
# still reach CI, and with the CPU architecture, so amd64 and arm64 queues never share an image.
# Hosted jobs reach the registry without logging in.
tag="$(sha256sum .buildkite/ci.Dockerfile | cut -c1-12)-$(date -u +%G-w%V)-$(uname -m)"
image="${BUILDKITE_HOSTED_REGISTRY_URL:?}/${BUILDKITE_PIPELINE_SLUG:?}-ci:$tag"

echo "--- :docker: $image"
if ! docker pull -q "$image"; then
  docker buildx build --pull --push --tag "$image" --file .buildkite/ci.Dockerfile .buildkite
  docker pull -q "$image"
fi

echo "+++ $1"
# The anonymous volume keeps root-owned node_modules out of the agent's checkout. Pass through
# any other variable the command reads, such as the parallel job index.
docker run --rm --init --tty --stop-timeout 20 \
  --volume "$PWD:/workdir" --volume /workdir/node_modules --workdir /workdir \
  --env BUILDKITE_PARALLEL_JOB --env BUILDKITE_PARALLEL_JOB_COUNT \
  "$image" bash -euo pipefail -c "$1"
