# Papoose TCK

Runs the OSGi R4.2 TCK against the Papoose framework, and reports the results and the code
coverage that the TCK gives.

## Contents

| Path | Contents |
|---|---|
| `runner/TckRunner.java` | Runs one TCK test class in a JVM and prints one line per test |
| `scripts/build-tck.sh` | Builds the TCK suites from the OSGi source, and compiles the runner |
| `scripts/build-runner.sh` | Compiles the runner against a built TCK |
| `scripts/build-papoose.sh` | Exports and builds a tree of a Papoose repo for a TCK run |
| `scripts/run.py` | Runs TCK suites against a tree and writes one results file |
| `scripts/status.py` | Writes a `STATUS.md` summary and a pass rate badge file from a results file |
| `scripts/unit-tests.sh` | Runs the Maven tests of a tree, and prints their coverage data files |
| `scripts/get-jacoco.sh` | Gets the JaCoCo agent and command line jars |
| `scripts/coverage.sh` | Writes a JaCoCo report from the coverage data of TCK and test runs |
| `scripts/coverage_summary.py` | Prints the coverage of a report, and writes a badge file |
| `scripts/coveralls.sh` | Sends the coverage report of a tree to the Coveralls project of its repo |
| `patches/` | Native code for macOS arm64, which `build-tck.sh` adds to its copy of the TCK |
| `.github/workflows/tck.yml` | Runs the TCK in CI and publishes the results to `gh-pages` |

All output goes to `build/`, which git ignores.

## Requirements

- JDK 11 for the TCK build with Ant, and JDK 17 to compile the runner and run the tests.
  The scripts default to the SDKMAN JDKs `11.0.25-zulu` and `17.0.12-oracle`. Set
  `JAVA11_HOME`, `JAVA_HOME` or `TCK_JAVA_HOME` to use others.
- Apache Ant, rsync and Python 3.
- A checkout of [osgi/osgi](https://github.com/osgi/osgi) at the R4.2 commit `7f0db3b`.

## Use

```sh
# 1. Build the TCK and the runner, once.
scripts/build-tck.sh ~/p5e/osgi-r4v42

# 2. Build the papoose-core commit or working tree to test.
scripts/build-papoose.sh ~/p5e/papoose-core 6be62f9 6be62f9
scripts/build-papoose.sh ~/p5e/papoose-core my-change --working-tree

# 3. Run the TCK. Add --jacoco-agent to record the coverage.
scripts/get-jacoco.sh ~/p5e/papoose-core 0.8.16
python3 -I scripts/run.py 6be62f9 --checks ~/p5e/checks --status ~/p5e/STATUS.md \
    --jacoco-agent build/jacoco/org.jacoco.agent-0.8.16-runtime.jar

# 4. Write the coverage report: build/coverage/6be62f9/html/index.html
scripts/coverage.sh 6be62f9

# 5. Or write it from the TCK and the Maven tests of the tree.
scripts/coverage.sh 6be62f9 build/coverage/6be62f9.exec $(scripts/unit-tests.sh 6be62f9)
```

`run.py --badge FILE` writes the pass rate as a shields.io endpoint file, for example
`{"label": "TCK", "message": "227 of 481 passed"}`. The count has every test of the results
file: a class that did not load counts as one test, and a `NOT_RUN` row counts as the number of
tests in its message.

`unit-tests.sh` runs `./mvnw install` in the tree, because the pax-exam tests of the `tck`
modules get the bundles from the Maven local repository. For papoose-core it adds the `tck`
profile. The tests use the classes that the TCK ran, so JaCoCo can merge the data. `coverage.sh`
prints a warning when a class does not match its coverage data.

A compendium repo needs a papoose-core tree, which `build-papoose.sh` installs in the Maven
local repository `build/m2` first:

```sh
scripts/build-papoose.sh ~/p5e/papoose-core papoose-core
scripts/build-papoose.sh ~/p5e/papoose-log papoose-log
python3 -I scripts/run.py papoose-log --project papoose-log --core papoose-core \
    --checks build/checks --jacoco-agent build/jacoco/org.jacoco.agent-0.8.16-runtime.jar
scripts/coverage.sh papoose-log
```

`run.py --secure` runs only the secure and permission suites with a security manager. Its
coverage goes to `build/coverage/<name>-sm.exec`, and `coverage.sh` merges it.

## CI

`.github/workflows/tck.yml` runs on a push to `main`, on a manual start, and on a
`repository_dispatch` event of type `papoose-push` with this `client_payload`:

```json
{"repo": "papoose-core", "commit": "<commit>"}
```

A papoose-core event, a push and a manual start run the suites of all five repos against their
`master` branches. An event from a compendium repo runs the suite of that repo. The cache holds
the built TCK suites, with a key from the OSGi commit, `scripts/build-tck.sh` and `patches/`. A
run on `main` replaces the folder of each tested project on the `gh-pages` branch, for example
`papoose-log/`:

| File | Contents |
|---|---|
| `STATUS.md` | The results summary |
| `<time>-<project>-<commit>.tsv` | The results |
| `tck.json` | The shields.io endpoint file for the TCK pass rate badge |
| `coverage.json` | The shields.io endpoint file for the coverage badge of the TCK and the Maven tests |
| `coverage.txt` | The line and branch coverage of the TCK and the Maven tests |

The HTML coverage report and the Maven test log are in the run's `coverage-<project>` artifact.
A run on `main` also sends the coverage report to the Coveralls project of each tested repo, for
the `master` commit that it tested. The repo token of each Coveralls project goes in a secret of
this repo: `COVERALLS_TOKEN_PAPOOSE_CORE`, `COVERALLS_TOKEN_PAPOOSE_CONFIG`,
`COVERALLS_TOKEN_PAPOOSE_EVENT`, `COVERALLS_TOKEN_PAPOOSE_HTTP` and `COVERALLS_TOKEN_PAPOOSE_LOG`.
Without the secret, the run sends nothing for that repo. Coveralls counts the lines and the
branches together, so its value is lower than the line coverage of the badge.
GitHub Pages must publish from the root of the `gh-pages` branch. The badges of papoose-core:

```markdown
![TCK](https://img.shields.io/endpoint?url=https://papoose.github.io/papoose-tck/papoose-core/tck.json)
![Coverage](https://img.shields.io/endpoint?url=https://papoose.github.io/papoose-tck/papoose-core/coverage.json)
```

## macOS arm64 patch

The R4.2 TCK has native libraries for macOS on x86 and PowerPC only. On an arm64 Mac, no
`Bundle-NativeCode` clause matches, and eight tests of `DivTests` and `FrameworkLaunchTests`
cannot pass. `build-tck.sh` changes its copy of the TCK, so the results of these tests do not come
from the unmodified TCK:

- `patches/macosx-aarch64.patch` adds a clause with `processor=aarch64` to the native code bundles
  that must start: `div.tb2`, `div.tb16`, `div.tb18`, `div.tb20`, `div.tb22` and `launch.tb2`. It
  changes no test code.
- `patches/macosx_aarch64/libNative.dylib` is the TCK's own `NativeCodeI.c`, compiled for arm64.
  To build it again, run this in `org.osgi.test.cases.framework/resources/div.tb2/macosx_x86` of
  the OSGi source:

  ```sh
  cc -arch arm64 -dynamiclib -Os -install_name libNative.dylib \
      -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" -o libNative.dylib NativeCodeI.c
  ```

## Results

Each line of a results file has five tab-separated fields: suite, test class, test method,
result and message. The result is one of `PASS`, `FAIL`, `ERROR`, `TIMEOUT`, `NOT_RUN` or
`CLASS_SETUP_FAILED`.

## Coverage

`TckRunner` ends each JVM with `Runtime.halt()`, which skips the JaCoCo agent's shutdown hook.
So the runner writes the coverage data itself before the halt, through the agent's runtime
API. Without the agent, it does nothing.

## Scope

| Project | Suites |
|---|---|
| papoose-core | framework, framework.launch, framework.secure, framework.launch.secure, packageadmin, startlevel, permissionadmin, condpermadmin, url |
| papoose-config | cm |
| papoose-event | event |
| papoose-http | http |
| papoose-log | log |

The service bundles of the compendium repos have no bundle activator. So `run.py` puts the
service jar and its dependencies on the classpath, starts the service as a Papoose boot level
service, and exports the service API packages from the system bundle. papoose-config has no
boot level service, so the cm suite finds no Configuration Admin service. The compendium suites
run without the Papoose URL handlers service, which the url suite tests.
