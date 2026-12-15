# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0

"""Runs OSGi TCK suites against a Papoose framework build.

Each test class runs in its own JVM. The results go to
<checks>/<UTC start time>-<project>-<commit>.tsv, one line per test:
suite, test class, test method, result, message.

Usage:
  python3 -I run.py <name> [--build DIR] [--tree DIR] [--checks DIR]
                    [--suites a,b,...] [--secure] [--java-home DIR]
                    [--jacoco-agent JAR] [--status FILE]

<name> is the Papoose tree under <build>/verify/<name>. Its COMMIT file names
the tested commit, which goes in the name of the results file.
"""

import argparse
import collections
import datetime
import glob
import os
import shutil
import subprocess
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
CORE_SUITES = [
    "framework", "framework.launch", "framework.secure", "framework.launch.secure",
    "packageadmin", "startlevel", "permissionadmin", "condpermadmin", "url",
]


def parse_args():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("name", help="the Papoose tree under <build>/verify/")
    p.add_argument("legacy_secure", nargs="?", help=argparse.SUPPRESS)
    p.add_argument("--build", default=os.environ.get("PAPOOSE_TCK_BUILD", os.path.join(os.path.dirname(HERE), "build")),
                   help="folder with tck/, runner/ and verify/ (default: ../build, or $PAPOOSE_TCK_BUILD)")
    p.add_argument("--tree", help="the Papoose tree (default: <build>/verify/<name>)")
    p.add_argument("--checks", default=os.path.join(os.getcwd(), "checks"), help="folder for the results file (default: ./checks)")
    p.add_argument("--status", help="STATUS.md to write from the results (default: none)")
    p.add_argument("--project", default="papoose-core", help="project name in the results file name")
    p.add_argument("--suites", default=",".join(CORE_SUITES), help="comma-separated suites (default: the nine core suites)")
    p.add_argument("--secure", action="store_true", help="run only the secure and permission suites, with a security manager")
    p.add_argument("--java-home", default=os.environ.get("TCK_JAVA_HOME", os.path.expanduser("~/.sdkman/candidates/java/17.0.12-oracle")),
                   help="JDK that runs the tests (default: $TCK_JAVA_HOME, or the SDKMAN JDK 17)")
    p.add_argument("--jacoco-agent", help="JaCoCo agent jar; writes coverage to <build>/coverage/<name>.exec")
    p.add_argument("--timeout", type=int, default=600, help="seconds for each test class JVM (default: 600)")
    args = p.parse_args()
    args.secure = args.secure or args.legacy_secure is not None
    return args


def suite_config(tck):
    base = {"report": "true", "osgi.compatibility.bootdelegation": "false", "osgi.resolverMode": "strict"}
    multi = {"osgi.support.multipleHosts": "true"}
    secure = {"org.osgi.framework.security": "osgi", "org.osgi.framework.trust.repositories": tck + "/cnf/keystore"}
    fwk = dict(multi, **{
        "org.osgi.framework.executionenvironment": "div/tb7a,OSGi/Minimum-1.0,OSGi/Minimum-1.1,OSGi/Minimum-1.2,JRE-1.1,J2SE-1.2,J2SE-1.3,J2SE-1.4,J2SE-1.5",
        "org.osgi.test.cases.framework.div.tb12": "abc",
        "org.osgi.test.cases.framework.div.tb15": "abc",
        "org.osgi.test.cases.framework.div.tb16": "xyz"})
    suites = {
        "framework": ("fw", fwk),
        "framework.launch": ("nofw", dict(multi, noframework="true")),
        "framework.secure": ("fw", dict(multi, **secure)),
        "framework.launch.secure": ("nofw", dict(multi, noframework="true", **{
            "org.osgi.test.cases.framework.launch.secure.trust.repository": tck + "/cnf/keystore"})),
        "packageadmin": ("fw", {}),
        "startlevel": ("fw", {}),
        "permissionadmin": ("fw", secure),
        "condpermadmin": ("fw", secure),
        "url": ("fw", {}),
    }
    return base, suites


def papoose_props(suite):
    """Properties that make Papoose start the services and export the packages that the TCK needs."""
    props = {"tck.extra.packages": "org.osgi.framework.hooks.service;version=1.0,org.osgi.framework.launch;version=1.0"}
    for svc in ("packageAdmin", "startLevel", "urlHandlers", "permissionAdmin", "conditionalPermissionAdmin"):
        props["org.papoose.service.boot." + svc] = "true"
    impls = {"start-level": "StartLevelImpl", "package-admin": "PackageAdminImpl",
             "url-handlers": "URLStreamHandlerServiceImpl", "permission-admin": "PermissionAdminImpl"}
    if suite == "condpermadmin":
        impls["cnd-perm-admin"] = "ConditionalPermissionAdminImpl"
    props["org.papoose.service.boot"] = ",".join(impls)
    props.update({k: "org.papoose.core." + v for k, v in impls.items()})
    return props


def main():
    args = parse_args()
    build = os.path.abspath(args.build)
    tck = build + "/tck"
    tree = os.path.abspath(args.tree or build + "/verify/" + args.name)
    tag = args.name + ("-sm" if args.secure else "")
    java = os.path.join(args.java_home, "bin", "java")

    junit = glob.glob(tck + "/licensed/repo/com.springsource.junit/*3.8*.jar")[0]
    cp = open(tree + "/framework/cp.txt").read().strip().split(":")
    classpath = [build + "/runner"] + glob.glob(tree + "/framework/target/framework-*.jar") + [
        c for c in cp if "junit" not in c and "hamcrest" not in c]
    try:
        commit = open(tree + "/COMMIT").read().strip()
    except FileNotFoundError:
        sys.exit("missing " + tree + "/COMMIT: write the tested commit hash into it")

    agent = []
    if args.jacoco_agent:
        os.makedirs(build + "/coverage", exist_ok=True)
        dest = os.path.join(build, "coverage", tag + ".exec")
        if os.path.exists(dest):
            os.remove(dest)
        agent = [f"-javaagent:{os.path.abspath(args.jacoco_agent)}=destfile={dest},append=true"]
        print("coverage:", dest, flush=True)

    base, suites = suite_config(tck)
    wanted = [s.strip() for s in args.suites.split(",") if s.strip()]
    unknown = [s for s in wanted if s not in suites]
    if unknown:
        sys.exit("unknown suites: " + ", ".join(unknown))
    if args.secure:
        wanted = [s for s in wanted if "secure" in s or "perm" in s]

    policy = build + "/runner/all.policy"
    with open(policy, "w") as f:
        f.write("grant { permission java.security.AllPermission; };\n")
    shutil.rmtree(build + "/verify/work-" + tag, ignore_errors=True)
    os.makedirs(args.checks, exist_ok=True)
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    report_path = os.path.join(os.path.abspath(args.checks), f"{stamp}-{args.project}-{commit}.tsv")
    print("results:", report_path, flush=True)

    with open(report_path, "w") as report:
        for suite in wanted:
            mode, extra = suites[suite]
            jar = f"{tck}/org.osgi.test.cases.{suite}/generated/org.osgi.test.cases.{suite}.jar"
            manifest = zipfile.ZipFile(jar).read("META-INF/MANIFEST.MF").decode().replace("\r\n", "\n").replace("\n ", "")
            classes = [l for l in manifest.split("\n") if l.startswith("Test-Cases:")][0].split(":", 1)[1].strip().split(",")
            count = collections.Counter()
            for cls in classes:
                work = f"{build}/verify/work-{tag}/{suite}/{cls.split('.junit.')[-1]}"
                os.makedirs(work)
                props = dict(base, **extra)
                props["org.osgi.framework.storage"] = work + "/storage"
                props["org.osgi.test.cases.framework.launch.storageroot"] = work + "/launchStorage"
                if mode == "fw":
                    props.update(papoose_props(suite))
                path = classpath + ([jar, junit] if mode == "nofw" else [])
                cmd = [java, *agent, "-Djava.security.policy=" + policy, "-Dsun.reflect.inflationThreshold=2147483647",
                       *(["-Djava.security.manager"] if args.secure else []),
                       "-cp", ":".join(path), "TckRunner", mode, cls, junit, jar]
                cmd += [f"{k}={v}" for k, v in props.items()]
                with open(work + "/log.txt", "w") as log:
                    try:
                        rc = subprocess.run(cmd, cwd=work, stdout=log, stderr=subprocess.STDOUT, timeout=args.timeout).returncode
                    except subprocess.TimeoutExpired:
                        rc = "killed"
                record(work + "/log.txt", suite, cls, rc, count, report)
                report.flush()
            print(suite, dict(count), flush=True)

    if args.status:
        subprocess.run([sys.executable, "-I", os.path.join(HERE, "status.py"), report_path, "--out", args.status], check=True)


def record(log_path, suite, cls, rc, count, report):
    """Writes the results of one test class from its log to the report."""
    started, done, setup, n = [], set(), None, None
    for line in open(log_path, errors="replace"):
        if "@@" not in line:
            continue
        f = line[line.index("@@"):].rstrip("\n").split("\t")
        if f[0] == "@@COUNT":
            n = int(f[1])
        elif f[0] == "@@START":
            started.append(f[1])
        elif f[0] == "@@RESULT":
            done.add(f[1])
            count[f[2]] += 1
            report.write(f"{suite}\t{cls}\t{f[1]}\t{f[2]}\t{f[3] if len(f) > 3 else ''}\n")
        elif f[0] == "@@SETUP":
            setup = f[1]
    if n is None:
        count["CLASS_SETUP_FAILED"] += 1
        report.write(f"{suite}\t{cls}\t-\tCLASS_SETUP_FAILED\t{setup or rc}\n")
    elif len(done) < n:
        count["NOT_RUN"] += n - len(done)
        report.write(f"{suite}\t{cls}\t-\tNOT_RUN\t{n - len(done)} of {n}, rc={rc}, last={started[-1] if started else None}\n")


if __name__ == "__main__":
    main()
