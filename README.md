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
| `scripts/status.py` | Writes a `STATUS.md` summary from a results file |
| `scripts/get-jacoco.sh` | Gets the JaCoCo agent and command line jars |
| `scripts/coverage.sh` | Writes a JaCoCo report from the coverage data of TCK runs |
| `scripts/coverage_summary.py` | Prints the coverage of a report, and writes a badge file |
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
```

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
the built TCK suites, with a key from the OSGi commit and `scripts/build-tck.sh`. A run on
`main` replaces the folder of each tested project on the `gh-pages` branch, for example
`papoose-log/`:

| File | Contents |
|---|---|
| `STATUS.md` | The results summary |
| `<time>-<project>-<commit>.tsv` | The results |
| `coverage.json` | The shields.io endpoint file for the coverage badge |
| `coverage.txt` | The line and branch coverage |

The HTML coverage report is in the run's `coverage-<project>` artifact. GitHub Pages must
publish from the root of the `gh-pages` branch. The badge of papoose-core:

```markdown
![TCK coverage](https://img.shields.io/endpoint?url=https://papoose.github.io/papoose-tck/papoose-core/coverage.json)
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
