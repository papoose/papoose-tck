#!/usr/bin/env bash
# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0
#
# Gets the JaCoCo agent and command line jars into $BUILD/jacoco with a Maven wrapper.
#
# Usage: get-jacoco.sh <maven project> <version>
#
# The agent is $BUILD/jacoco/org.jacoco.agent-<version>-runtime.jar. Give it to run.py with
# --jacoco-agent.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="${1:?usage: get-jacoco.sh <maven project> <version>}"
version="${2:?usage: get-jacoco.sh <maven project> <version>}"
dest="$(mkdir -p "${BUILD:-$here/../build}/jacoco" && cd "${BUILD:-$here/../build}/jacoco" && pwd)"

for artifact in "org.jacoco.agent:$version:jar:runtime" "org.jacoco.cli:$version:jar:nodeps"; do
    file="$dest/$(echo "$artifact" | awk -F: '{print $1 "-" $2 "-" $4 ".jar"}')"
    [ -f "$file" ] && continue
    (cd "$project" && ./mvnw -B -q dependency:copy -Dartifact="org.jacoco:$artifact" \
        -DoutputDirectory="$dest")
done
