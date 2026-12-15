#!/usr/bin/env bash
# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0
#
# Exports a Papoose repo tree, builds the module that the TCK runs, and writes the classpath of
# that module to <module>/cp.txt, for run.py.
#
# Usage: build-papoose.sh <checkout> <name> [<commit> | --working-tree]
#
#   <checkout>      a checkout of papoose-core or of a compendium repo
#   <name>          the tree name under $BUILD/verify; run.py takes the same name
#   <commit>        the commit to export (default: HEAD)
#   --working-tree  export HEAD plus the uncommitted and new files of the checkout
#
# Environment:
#   BUILD             output folder (default: ../build)
#   MAVEN_REPO_LOCAL  Maven local repository for the build (default: $BUILD/m2, which reads
#                     the artifacts that it does not have from ~/.m2/repository). An empty
#                     value uses the Maven default.
#
# For papoose-core, the module is framework, and the build installs papoose-core in the Maven
# local repository. The compendium repos get papoose-core from there. For a compendium repo,
# the module is the module of the root POM that is not tck.
#
# The tree's COMMIT file gets the short commit hash, or <name> for --working-tree. run.py puts
# it in the name of the results file. The Papoose jars in cp.txt of papoose-core point into the
# tree, so builds of two trees do not interfere.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
usage="usage: build-papoose.sh <checkout> <name> [<commit> | --working-tree]"
repo="$(cd "${1:?$usage}" && pwd)"
name="${2:?$usage}"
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

maven=(-B -q)
repo_local="${MAVEN_REPO_LOCAL-$build/m2}"
if [ -n "$repo_local" ]; then
    mkdir -p "$repo_local"
    maven+=("-Dmaven.repo.local=$(cd "$repo_local" && pwd)"
            "-Dmaven.repo.local.tail=$HOME/.m2/repository")
fi
if [ -d "$tree/framework" ]; then
    module=framework
    goal=install
else
    module="$(sed -n 's#.*<module>\(.*\)</module>.*#\1#p' "$tree/pom.xml" | grep -vx tck | head -1)"
    goal=package
fi

chmod +x "$tree/mvnw"
(cd "$tree" && ./mvnw "${maven[@]}" -DskipTests "$goal" dependency:build-classpath \
    -Dmdep.outputFile=cp.txt -pl "$module" -am)
echo "built: $tree (COMMIT $(cat "$tree/COMMIT"), module $module)"
