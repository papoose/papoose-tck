// SPDX-FileCopyrightText: the original author or authors
// SPDX-License-Identifier: Apache-2.0

import java.io.*;
import java.lang.reflect.*;
import java.util.*;
import java.util.concurrent.*;
import org.osgi.framework.*;
import org.osgi.framework.launch.*;
import org.osgi.service.packageadmin.PackageAdmin;

/**
 * Runs one OSGi TCK test class. All JUnit access is reflective so the classes
 * come from the test bundle's own wiring.
 *
 * args: mode(fw|nofw) testClass junitBundle testBundle [key=value ...]
 */
public class TckRunner {
    static final PrintStream OUT = System.out;

    // Test shim: this class calls refreshPackages and then resolveBundles at once, and a late
    // asynchronous refresh can undo the resolve. Its bundle gets a PackageAdmin whose
    // refreshPackages returns only after PACKAGES_REFRESHED, as a fixed test would wait.
    static final String SYNC_REFRESH = "org.osgi.test.cases.framework.secure.junit.permissions.FilteredTestControl";

    public static void main(String[] args) throws Exception {
        int code = 0;
        try {
            run(args);
        } catch (Throwable t) {
            OUT.println("@@SETUP\t" + oneLine(t));
            t.printStackTrace();
            code = 2;
        }
        OUT.flush();
        dumpCoverage();
        Runtime.getRuntime().halt(code);
    }

    /**
     * Writes the JaCoCo coverage data, if the JVM runs with the JaCoCo agent. halt() skips the
     * shutdown hook that would write it. Reflection keeps the runner free of a JaCoCo dependency.
     */
    static void dumpCoverage() {
        try {
            Object agent = Class.forName("org.jacoco.agent.rt.RT").getMethod("getAgent").invoke(null);
            agent.getClass().getMethod("dump", boolean.class).invoke(agent, false);
        } catch (ClassNotFoundException e) {
            // no JaCoCo agent
        } catch (Throwable t) {
            OUT.println("@@COVERAGE\t" + oneLine(t));
        }
    }

    static void run(String[] args) throws Exception {
        boolean inFramework = args[0].equals("fw");
        Map<String, String> config = new HashMap<>();
        for (int i = 4; i < args.length; i++) {
            String[] kv = args[i].split("=", 2);
            config.put(kv[0], kv[1]);
            System.setProperty(kv[0], kv[1]);
        }

        if (config.containsKey("tck.extra.packages")) {
            // keep Papoose's default JRE packages and append the missing OSGi ones
            Properties defaults = new Properties();
            try (InputStream in = TckRunner.class.getClassLoader().getResourceAsStream("papoose.properties")) {
                defaults.load(in);
            }
            String packages = defaults.getProperty("org.osgi.framework.system.packages");
            if (packages == null) throw new IllegalStateException("no default system packages");
            config.put("org.osgi.framework.system.packages", packages + "," + config.get("tck.extra.packages"));
        }

        BundleContext context = null;
        Class<?> testClass;
        ClassLoader loader;
        if (inFramework) {
            FrameworkFactory factory = ServiceLoader.load(FrameworkFactory.class).iterator().next();
            Framework framework = factory.newFramework(config);
            framework.init(); // workaround: Papoose start() does not call init()
            framework.start();
            BundleContext system = framework.getBundleContext();
            if (args[1].equals(SYNC_REFRESH)) registerSyncRefresh(system);
            system.installBundle(new File(args[2]).toURI().toString()).start();
            Bundle test = system.installBundle(new File(args[3]).toURI().toString());
            test.start();
            context = test.getBundleContext();
            testClass = test.loadClass(args[1]);
        } else {
            testClass = Class.forName(args[1]);
        }
        loader = testClass.getClassLoader();

        Class<?> testType = loader.loadClass("junit.framework.Test");
        Class<?> suiteType = loader.loadClass("junit.framework.TestSuite");
        Class<?> resultType = loader.loadClass("junit.framework.TestResult");

        Object root;
        try {
            root = testClass.getMethod("suite").invoke(null);
        } catch (NoSuchMethodException e) {
            root = suiteType.getConstructor(Class.class).newInstance(testClass);
        }
        List<Object> tests = new ArrayList<>();
        flatten(root, suiteType, tests);
        OUT.println("@@COUNT\t" + tests.size());

        ExecutorService pool = Executors.newCachedThreadPool();
        final BundleContext ctx = context;
        for (Object test : tests) {
            String name = String.valueOf(test);
            OUT.println("@@START\t" + name);
            Future<String> future = pool.submit(() -> {
                Thread.currentThread().setContextClassLoader(loader);
                if (ctx != null) {
                    try {
                        test.getClass().getMethod("setBundleContext", BundleContext.class).invoke(test, ctx);
                    } catch (NoSuchMethodException ignored) {
                    }
                }
                Object result = resultType.getConstructor().newInstance();
                testType.getMethod("run", resultType).invoke(test, result);
                for (String kind : new String[]{"errors", "failures"}) {
                    Enumeration<?> e = (Enumeration<?>) resultType.getMethod(kind).invoke(result);
                    if (e.hasMoreElements()) {
                        Object failure = e.nextElement();
                        Throwable t = (Throwable) failure.getClass().getMethod("thrownException").invoke(failure);
                        return (kind.equals("errors") ? "ERROR\t" : "FAIL\t") + oneLine(t);
                    }
                }
                return "PASS\t";
            });
            String outcome;
            try {
                outcome = future.get(60, TimeUnit.SECONDS);
            } catch (TimeoutException e) {
                future.cancel(true);
                outcome = "TIMEOUT\t";
            } catch (ExecutionException e) {
                outcome = "ERROR\t" + oneLine(e.getCause());
            }
            OUT.println("@@RESULT\t" + name + "\t" + outcome);
        }
    }

    /** Registers a pass-through PackageAdmin with the highest ranking whose refreshPackages waits for the refresh. */
    static void registerSyncRefresh(BundleContext system) {
        PackageAdmin real = (PackageAdmin) system.getService(system.getServiceReference(PackageAdmin.class.getName()));
        InvocationHandler handler = (proxy, method, methodArgs) -> {
            boolean refresh = method.getName().equals("refreshPackages");
            CountDownLatch refreshed = new CountDownLatch(1);
            FrameworkListener listener = event -> {
                if (event.getType() == FrameworkEvent.PACKAGES_REFRESHED) refreshed.countDown();
            };
            if (refresh) system.addFrameworkListener(listener);
            try {
                Object result = method.invoke(real, methodArgs);
                if (refresh && !refreshed.await(20, TimeUnit.SECONDS)) OUT.println("shim: no PACKAGES_REFRESHED after 20 s");
                return result;
            } catch (InvocationTargetException e) {
                throw e.getCause();
            } finally {
                if (refresh) system.removeFrameworkListener(listener);
            }
        };
        Object wrapper = Proxy.newProxyInstance(PackageAdmin.class.getClassLoader(), new Class<?>[]{PackageAdmin.class}, handler);
        Hashtable<String, Object> props = new Hashtable<>();
        props.put(Constants.SERVICE_RANKING, Integer.MAX_VALUE);
        system.registerService(PackageAdmin.class.getName(), wrapper, props);
    }

    static void flatten(Object test, Class<?> suiteType, List<Object> out) throws Exception {
        if (suiteType.isInstance(test)) {
            Enumeration<?> e = (Enumeration<?>) suiteType.getMethod("tests").invoke(test);
            while (e.hasMoreElements()) flatten(e.nextElement(), suiteType, out);
        } else {
            out.add(test);
        }
    }

    static String oneLine(Throwable t) {
        while (t instanceof InvocationTargetException && t.getCause() != null) t = t.getCause();
        String s = String.valueOf(t);
        if (t.getCause() != null) s += " <- " + t.getCause();
        s = s.replaceAll("\\s+", " ");
        return s.length() > 300 ? s.substring(0, 300) : s;
    }
}
