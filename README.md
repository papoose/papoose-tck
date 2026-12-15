# Papoose TCK

Runs the OSGi R4.2 TCK against the Papoose framework, and reports the results and the code
coverage that the TCK gives.

## Contents

| Path | Contents |
|---|---|
| `runner/TckRunner.java` | Runs one TCK test class in a JVM and prints one line per test |
| `scripts/build-tck.sh` | Builds the TCK suites from the OSGi source, and compiles the runner |
| `scripts/build-runner.sh` | Compiles the runner against a built TCK |
| `scripts/build-papoose.sh` | Exports and builds a papoose-core tree for a TCK run |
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

`run.py --secure` runs only the secure and permission suites with a security manager. Its
coverage goes to `build/coverage/<name>-sm.exec`, and `coverage.sh` merges it.

## CI

`.github/workflows/tck.yml` runs on a push to `main`, on a manual start, and on a
`repository_dispatch` event of type `papoose-push` with this `client_payload`:

```json
{"repo": "papoose-core", "commit": "<commit>"}
```

A papoose-core event runs all the core suites against papoose-core `master`. Events from other
repos run nothing yet. The cache holds the built TCK suites, with a key from the OSGi commit and
`scripts/build-tck.sh`. A run on `main` replaces the project's folder on the `gh-pages` branch:

| File | Contents |
|---|---|
| `papoose-core/STATUS.md` | The results summary |
| `papoose-core/<time>-papoose-core-<commit>.tsv` | The results |
| `papoose-core/coverage.json` | The shields.io endpoint file for the coverage badge |
| `papoose-core/coverage.txt` | The line and branch coverage |

The HTML coverage report is in the run's `papoose-core` artifact. GitHub Pages must publish
from the root of the `gh-pages` branch. The badge:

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

The runner and its settings cover the nine core suites: framework, framework.launch,
framework.secure, framework.launch.secure, packageadmin, startlevel, permissionadmin,
condpermadmin and url. The compendium suites for the other Papoose repos need their service
bundles and settings, which come later.
