#!/usr/bin/env bash
# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0
#
# Writes a JaCoCo coverage report of a Papoose tree from the coverage data of TCK runs. The
# report has the classes of the tree only.
#
# Usage: coverage.sh <name> [exec ...]
#
#   <name>  the tree under $BUILD/verify that the TCK ran against
#   exec    coverage data files (default: $BUILD/coverage/<name>.exec and <name>-sm.exec)
#           Add a unit test file, such as core/target/jacoco.exec, to merge both kinds.
#
# Environment:
#   BUILD           output folder (default: ../build)
#   JACOCO_VERSION  JaCoCo version (default: 0.8.16, as in the papoose-core POM)
#
# The report goes to $BUILD/coverage/<name>/: jacoco.xml, html/ and summary.txt. The script
# gets the JaCoCo command line jar with the tree's Maven wrapper.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
name="${1:?usage: coverage.sh <name> [exec ...]}"
shift
build="$(cd "${BUILD:-$here/../build}" && pwd)"
tree="$build/verify/$name"
version="${JACOCO_VERSION:-0.8.16}"
out="$build/coverage/$name"

execs=("$@")
if [ ${#execs[@]} -eq 0 ]; then
    for f in "$build/coverage/$name.exec" "$build/coverage/$name-sm.exec"; do
        [ -f "$f" ] && execs+=("$f")
    done
fi
[ ${#execs[@]} -gt 0 ] || { echo "no coverage data for $name" >&2; exit 1; }

"$here/get-jacoco.sh" "$tree" "$version"
cli="$build/jacoco/org.jacoco.cli-$version-nodeps.jar"

rm -rf "$out"
mkdir -p "$out/classfiles"

# The class folders in the order of the TCK classpath: the module that build-papoose.sh built,
# then the jars of its cp.txt that are in the tree, then the other modules. When two modules
# have a class with the same name, the JVM loads the copy that comes first, and the JaCoCo
# report refuses both copies. So a folder that repeats a class of an earlier folder goes to the
# report as a copy without it. For a compendium tree, the report has only the classes of that
# repo. The modules under tck/ hold tests, and the report leaves them out.
cp_file="$(ls "$tree"/*/cp.txt | head -1)"
ordered() {
    echo "$(dirname "$cp_file")/target/classes"
    tr ':' '\n' < "$cp_file" | grep "^$tree/.*/target/[^/]*\.jar$" |
        sed 's#/target/[^/]*\.jar$#/target/classes#'
    find "$tree" -type d -path '*/target/classes' -not -path "$tree/tck/*" | sort
}
args=()
seen="$out/seen.txt"
: > "$seen"
while IFS= read -r classes; do
    [ -d "$classes" ] || continue
    module="$(dirname "$(dirname "$classes")")"
    (cd "$classes" && find . -name '*.class' | sort) > "$out/list.txt"
    comm -12 "$out/list.txt" "$seen" > "$out/repeated.txt"
    if [ -s "$out/repeated.txt" ]; then
        copy="$out/classfiles/${module#"$tree"/}"
        mkdir -p "$copy"
        cp -R "$classes/." "$copy/"
        (cd "$copy" && tr '\n' '\0' < "$out/repeated.txt" | xargs -0 rm)
        echo "left out of ${module#"$tree"/}, an earlier module has them:" >&2
        sed 's#^\./#  #' "$out/repeated.txt" >&2
        classes="$copy"
    fi
    sort -mu -o "$seen" "$seen" "$out/list.txt"
    args+=(--classfiles "$classes")
    [ -d "$module/src/main/java" ] && args+=(--sourcefiles "$module/src/main/java")
done < <(ordered | awk '!done[$0]++')
rm -f "$seen" "$out/list.txt" "$out/repeated.txt"

java -jar "$cli" report "${execs[@]}" "${args[@]}" --name "$name" \
    --xml "$out/jacoco.xml" --html "$out/html" > "$out/report.log"
# JaCoCo leaves out the data of a class whose bytes differ from the bytes that the run loaded.
if grep -q 'does not match' "$out/report.log"; then
    echo "warning: $(grep -c 'does not match' "$out/report.log") classes do not match their" \
        "coverage data, see $out/report.log" >&2
fi
python3 -I "$here/coverage_summary.py" "$out/jacoco.xml" | tee "$out/summary.txt"
