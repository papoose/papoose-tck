#!/usr/bin/env bash
# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0
#
# Sends the coverage report of a Papoose tree to the Coveralls project of its repo, for the
# commit of a checkout of that repo.
#
# Usage: coveralls.sh <name> <checkout> [option ...]
#
#   <name>      the tree under $BUILD/verify; the report is $BUILD/coverage/<name>/jacoco.xml,
#               which coverage.sh writes
#   <checkout>  a git checkout of the repo at the commit of the tree
#   option      more options for "coveralls report", such as --dry-run
#
# Environment:
#   COVERALLS_REPO_TOKEN       the repo token of the Coveralls project; without it, the script
#                              sends nothing
#   COVERALLS_GIT_BRANCH       the branch of the commit (default: master)
#   COVERAGE_REPORTER_VERSION  the Coveralls reporter version (default: v0.6.22)
#   BUILD                      output folder (default: ../build)
#
# The reporter runs in the checkout, so that the source paths of the report are relative to
# the root of the repo, and the commit, the branch and the repo name are those of the repo,
# not those of papoose-tck. The reporter is a Linux binary.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
usage="usage: coveralls.sh <name> <checkout> [option ...]"
name="${1:?$usage}"
checkout="$(cd "${2:?$usage}" && pwd)"
shift 2
build="$(cd "${BUILD:-$here/../build}" && pwd)"
report="$build/coverage/$name/jacoco.xml"
version="${COVERAGE_REPORTER_VERSION:-v0.6.22}"

if [ -z "${COVERALLS_REPO_TOKEN:-}" ]; then
    echo "no COVERALLS_REPO_TOKEN for $name, nothing sent to Coveralls" >&2
    exit 0
fi
[ -f "$report" ] || { echo "no coverage report $report" >&2; exit 1; }

case "$(uname -m)" in
    x86_64) file=coveralls-linux-x86_64.tar.gz ;;
    aarch64|arm64) file=coveralls-linux-aarch64.tar.gz ;;
    *) echo "no Coveralls reporter for $(uname -m)" >&2; exit 1 ;;
esac
bin="$build/coveralls/$version"
if [ ! -x "$bin/coveralls" ]; then
    mkdir -p "$bin"
    url="https://github.com/coverallsapp/coverage-reporter/releases/download/$version"
    curl -fsSL -o "$bin/$file" "$url/$file"
    curl -fsSL -o "$bin/coveralls-checksums.txt" "$url/coveralls-checksums.txt"
    (cd "$bin" && grep " $file\$" coveralls-checksums.txt | sha256sum -c --quiet -)
    tar -xzf "$bin/$file" -C "$bin" coveralls
fi

remote="$(git -C "$checkout" remote get-url origin)"
repo="$(echo "$remote" | sed -E 's#^.*github\.com[:/]##; s#\.git$##')"
cd "$checkout"
COVERALLS_GIT_COMMIT="$(git rev-parse HEAD)" \
COVERALLS_GIT_BRANCH="${COVERALLS_GIT_BRANCH:-master}" \
COVERALLS_REPO_NAME="$repo" \
    "$bin/coveralls" report "$report" --format jacoco --base-path '**/src/main/java' "$@"
