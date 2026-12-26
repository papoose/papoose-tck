#!/usr/bin/env bash
# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0
#
# Builds the OSGi TCK suites and the TCK runner.
#
# Usage: build-tck.sh <osgi source> [suite ...]
#
#   <osgi source>  a checkout of https://github.com/osgi/osgi at the R4.2 commit 7f0db3b
#   suite          suites to build (default: the nine core suites and cm, event, http, log)
#
# Environment:
#   BUILD          output folder (default: ../build)
#   JAVA11_HOME    JDK 11 for Ant (default: the SDKMAN JDK 11)
#   JAVA_HOME      JDK that compiles the runner (default: the SDKMAN JDK 17)
#
# The build copies the source to $BUILD/tck, because the build writes into the source tree. It
# then adds the macOS arm64 native code from patches/ to that copy.
# JDK 11 cannot compile the TCK's source level 1.3 and target 1.2, so the build uses 1.7. The
# TCK's ee.minimum boot classpath lacks java.lang.Deprecated, so the build uses the JDK's boot
# classes. The many "Missing plugin for command -signaturetest" lines do not stop the build.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
osgi="${1:?usage: build-tck.sh <osgi source> [suite ...]}"
shift
suites=("$@")
if [ ${#suites[@]} -eq 0 ]; then
    suites=(framework framework.launch framework.secure framework.launch.secure
            packageadmin startlevel permissionadmin condpermadmin url
            cm event http log)
fi
build="${BUILD:-$here/../build}"
java11="${JAVA11_HOME:-$HOME/.sdkman/candidates/java/11.0.25-zulu}"

mkdir -p "$build/tck"
rsync -a --exclude .git "$osgi/" "$build/tck/"
patch -d "$build/tck" -p1 < "$here/../patches/macosx-aarch64.patch"
rsync -a "$here/../patches/macosx_aarch64" \
    "$build/tck/org.osgi.test.cases.framework/resources/div.tb2/"

for s in "${suites[@]}"; do
    echo "building org.osgi.test.cases.$s"
    (cd "$build/tck/org.osgi.test.cases.$s" &&
     JAVA_HOME="$java11" ant -q -Dnodeploy=true -Djavac.source=1.7 -Djavac.target=1.7 \
         -Dproject.bootclasspath= publish)
done

echo "built: $build/tck"
"$here/build-runner.sh"
