#!/usr/bin/env bash
# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0
#
# Runs the Maven tests of a Papoose tree with the JaCoCo agent that the POM of the tree sets
# up, and prints the coverage data files that the tests write, one per line.
#
# Usage: unit-tests.sh <name>
#
#   <name>  the tree under $BUILD/verify that build-papoose.sh built
#
# Environment:
#   BUILD             output folder (default: ../build)
#   MAVEN_REPO_LOCAL  Maven local repository, as in build-papoose.sh
#
# The goal is install, because the pax-exam tests of the tck modules get the bundles from the
# Maven local repository. For papoose-core, the tck profile adds its tck module. A failed test
# does not stop the build. The Maven output goes to $BUILD/coverage/<name>-tests.log. Give the
# printed files to coverage.sh, with the coverage data of the TCK.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
name="${1:?usage: unit-tests.sh <name>}"
build="$(cd "${BUILD:-$here/../build}" && pwd)"
tree="$build/verify/$name"
log="$build/coverage/$name-tests.log"

maven=(-B -Dmaven.test.failure.ignore=true -Dcheckstyle.skip -Dspotbugs.skip)
repo_local="${MAVEN_REPO_LOCAL-$build/m2}"
if [ -n "$repo_local" ]; then
    mkdir -p "$repo_local"
    maven+=("-Dmaven.repo.local=$(cd "$repo_local" && pwd)"
            "-Dmaven.repo.local.tail=$HOME/.m2/repository")
fi
[ -d "$tree/framework" ] && maven+=(-Ptck)

# The JaCoCo agent appends to the data file of an earlier run.
find "$tree" -path '*/target/jacoco.exec' -delete
mkdir -p "$(dirname "$log")"
if ! (cd "$tree" && ./mvnw "${maven[@]}" install) > "$log" 2>&1; then
    tail -50 "$log" >&2
    echo "the build of $name failed, see $log" >&2
    exit 1
fi
grep -E '^\[[A-Z]+\] Tests run:' "$log" | grep -v ' in ' >&2 || true
find "$tree" -path '*/target/jacoco.exec' | sort
