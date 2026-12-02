#!/bin/sh
# The gate: `devbox run ci`. One check per line; the first that fails ends the run.
# Nothing here needs Docker, a cluster or a credential. The image is built and run by
# .github/workflows/ci.yml (scripts/smoke.sh); the code is compiled there, in the image's build.
set -eu
cd "$(dirname "$0")/.."

step() {
    printf '\n== %s\n' "$*"
    "$@"
}

step shellcheck scripts/*.sh
step hadolint Dockerfile
step actionlint .github/workflows/*.yml
# What actionlint does not look for: actions that are not pinned by commit, tokens with more
# rights than a job needs, text of an event pasted into a script. Offline: it reads the files only.
step zizmor --offline .github/workflows
# The Helm chart: lint, render, validate, unit tests and its agreement with the image, in a
# script of its own because it loops over Kubernetes versions and values files.
step sh scripts/chart.sh

printf '\n== ci: all checks passed\n'
