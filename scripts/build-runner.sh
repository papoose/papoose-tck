#!/usr/bin/env bash
# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0
#
# Compiles the TCK runner against the OSGi core jar of a built TCK.
#
# Usage: build-runner.sh
#
# Environment:
#   BUILD      output folder (default: ../build); the TCK must be in $BUILD/tck
#   JAVA_HOME  JDK that compiles the runner (default: the SDKMAN JDK 17)
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
build="${BUILD:-$here/../build}"
java17="${JAVA_HOME:-$HOME/.sdkman/candidates/java/17.0.12-oracle}"

mkdir -p "$build/runner"
"$java17/bin/javac" --release 8 -nowarn -d "$build/runner" \
    -cp "$build/tck/cnf/repo/osgi.core/osgi.core-4.2.0.jar" "$here/../runner/TckRunner.java"
echo "built: $build/runner"
