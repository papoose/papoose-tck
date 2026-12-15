#!/usr/bin/env bash
# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0
#
# Exports a papoose-core tree, builds its framework module, and writes the framework classpath
# to framework/cp.txt, for run.py.
#
# Usage: build-papoose.sh <papoose-core> <name> [<commit> | --working-tree]
#
#   <papoose-core>  a papoose-core checkout
#   <name>          the tree name under $BUILD/verify; run.py takes the same name
#   <commit>        the commit to export (default: HEAD)
#   --working-tree  export HEAD plus the uncommitted and new files of the checkout
#
# Environment:
#   BUILD           output folder (default: ../build)
#
# The tree's COMMIT file gets the short commit hash, or <name> for --working-tree. run.py puts
# it in the name of the results file. The Papoose jars in cp.txt point into the tree, not into
# ~/.m2, so builds of two trees do not interfere.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "${1:?usage: build-papoose.sh <papoose-core> <name> [<commit> | --working-tree]}" && pwd)"
name="${2:?usage: build-papoose.sh <papoose-core> <name> [<commit> | --working-tree]}"
ref="${3:-HEAD}"
build="${BUILD:-$here/../build}"
tree="$build/verify/$name"

rm -rf "$tree"
mkdir -p "$tree"
if [ "$ref" = "--working-tree" ]; then
    git -C "$repo" archive HEAD | tar x -C "$tree"
    { git -C "$repo" diff --name-only HEAD; git -C "$repo" ls-files -o --exclude-standard; } |
    while read -r path; do
        if [ -e "$repo/$path" ]; then
            mkdir -p "$(dirname "$tree/$path")"
            cp -p "$repo/$path" "$tree/$path"
        else
            rm -f "$tree/$path"
        fi
    done
    echo "$name" > "$tree/COMMIT"
else
    git -C "$repo" archive "$ref" | tar x -C "$tree"
    git -C "$repo" rev-parse --short "$ref" > "$tree/COMMIT"
fi

chmod +x "$tree/mvnw"
(cd "$tree" && ./mvnw -B -q -DskipTests package dependency:build-classpath \
    -Dmdep.outputFile=cp.txt -pl framework -am)
echo "built: $tree (COMMIT $(cat "$tree/COMMIT"))"
