const net = require("net");
const path = require("path");
const { spawn, execFile } = require("child_process");

const projectDir = path.join(__dirname, "..");
require("dotenv").config({ path: path.join(projectDir, ".env") });
require("dotenv").config({ path: path.join(projectDir, ".env.api") });

const mode = process.argv[2];
let server;
let serverClosed = false;
let activeTest;
let stopping;
let interrupted = false;

function checkConfiguration() {
  if (!['api', 'all'].includes(mode) || (mode === 'all' && process.argv.length !== 3) ||
      (mode === 'api' && process.argv.length > 4)) {
    throw new Error("Use npm run api:test:auto -- [collection filename], or npm run test:all.");
  }

  const port = Number(process.env.PORT || 3000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error("PORT must be a valid TCP port number.");
  }

  const baseUrl = new URL(process.env.API_BASE_URL || `http://localhost:${port}`);
  if (baseUrl.protocol !== "http:" || !["localhost", "127.0.0.1", "[::1]"].includes(baseUrl.hostname) ||
      Number(baseUrl.port || 80) !== port || baseUrl.pathname !== "/" || baseUrl.search || baseUrl.hash ||
      baseUrl.username || baseUrl.password) {
    throw new Error("API_BASE_URL must point to the local application on PORT for automatic startup.");
  }
  return { port, baseUrl: baseUrl.origin };
}

function checkPort(port) {
  return new Promise((resolve, reject) => {
    const probe = net.createServer();
    probe.once("error", (err) => {
      reject(new Error(err.code === "EADDRINUSE" ?
        `Port ${port} is already in use. Stop the existing application or choose a free PORT.` :
        `Could not check port ${port}: ${err.message}`));
    });
    probe.listen(port, () => probe.close(resolve));
  });
}

function runTest(script, args = []) {
  return new Promise((resolve, reject) => {
    activeTest = spawn(process.execPath, [path.join(__dirname, script), ...args], {
      cwd: projectDir,
      stdio: "inherit",
      windowsHide: true,
    });
    activeTest.once("error", reject);
    activeTest.once("close", (code, signal) => {
      activeTest = undefined;
      resolve(code === 0 && !signal);
    });
  });
}

function startServer(port) {
  const windows = process.platform === "win32";
  serverClosed = false;
  server = spawn(windows ? "cmd.exe" : "npm",
    windows ? ["/d", "/s", "/c", "npm.cmd run dev"] : ["run", "dev"], {
      cwd: projectDir,
      stdio: ["ignore", "pipe", "pipe"],
      windowsHide: true,
      detached: !windows,
    });
  server.once("close", () => { serverClosed = true; });
  server.stderr.on("data", () => {});
  server.stdout.on("data", () => {});

  return new Promise((resolve, reject) => {
    let output = "";
    const timer = setTimeout(() => finish(new Error("Application startup timed out.")), 30000);
    const onClose = (code) => finish(new Error(`Application exited before it was ready (exit ${code}).`));
    const onError = (err) => finish(new Error(`Could not start application: ${err.message}`));
    const onData = (chunk) => {
      output = (output + chunk.toString()).slice(-2000);
      if (output.includes(`Server running on http://localhost:${port}`)) finish();
    };
    function finish(err) {
      clearTimeout(timer);
      server.removeListener("close", onClose);
      server.removeListener("error", onError);
      server.stdout.removeListener("data", onData);
      if (err) reject(err);
      else resolve();
    }
    server.once("close", onClose);
    server.once("error", onError);
    server.stdout.on("data", onData);
  });
}

async function waitForHttp(baseUrl) {
  for (let attempt = 0; attempt < 30; attempt += 1) {
    if (serverClosed || interrupted) throw new Error("Application stopped before it was ready.");
    try {
      const response = await fetch(`${baseUrl}/auth/login`, { signal: AbortSignal.timeout(1000) });
      if (response.ok) return;
    } catch (err) {
      // The listener may be starting after the application prints its startup message.
    }
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  throw new Error("Application did not accept HTTP requests before the readiness timeout.");
}

function stopServer() {
  if (stopping) return stopping;
  if (!server || serverClosed) return Promise.resolve();
  const pid = server.pid;
  stopping = new Promise((resolve, reject) => {
    if (!pid) return resolve();
    if (process.platform === "win32") {
      execFile("taskkill", ["/PID", String(pid), "/T", "/F"], { windowsHide: true }, (err) => {
        if (err && !serverClosed) reject(new Error(`Could not stop the test application: ${err.message}`));
        else resolve();
      });
    } else {
      try {
        process.kill(-pid, "SIGTERM");
        resolve();
      } catch (err) {
        if (err.code === "ESRCH") resolve();
        else reject(err);
      }
    }
  });
  return stopping;
}

for (const signal of ["SIGINT", "SIGTERM"]) {
  process.once(signal, () => {
    interrupted = true;
    process.exitCode = signal === "SIGINT" ? 130 : 143;
    if (activeTest) activeTest.kill(signal);
    stopServer().catch((err) => console.error(err.message));
  });
}

async function main() {
  let databasePassed;
  let apiPassed;
  try {
    const { port, baseUrl } = checkConfiguration();
    if (mode === "all") {
      console.log("Running PostgreSQL tests...");
      databasePassed = await runTest("testDatabase.js");
      if (!databasePassed || interrupted) return;
    }

    await checkPort(port);
    console.log(`Starting application on port ${port} with npm run dev...`);
    await startServer(port);
    await waitForHttp(baseUrl);
    console.log("Application is ready. Running Postman tests...");
    apiPassed = await runTest("testApi.js", mode === "api" ? process.argv.slice(3) : []);
    if (serverClosed) {
      console.error("The test application stopped before the API tests finished.");
      apiPassed = false;
    }
  } catch (err) {
    console.error(`Test automation failed: ${err.message}`);
    process.exitCode = process.exitCode || 1;
  } finally {
    try {
      await stopServer();
      if (server) console.log("Stopped the application started by this test run.");
    } catch (err) {
      console.error(err.message);
      process.exitCode = 1;
    }
    if (mode === "all") {
      console.log(`Combined summary: database ${databasePassed ? "PASS" : "FAIL"}, ` +
        `API ${apiPassed === undefined ? "NOT RUN" : apiPassed ? "PASS" : "FAIL"}.`);
    } else {
      console.log(`Automatic API test summary: ${apiPassed ? "PASS" : "FAIL"}.`);
    }
    if ((mode === "all" && !databasePassed) || !apiPassed) process.exitCode = process.exitCode || 1;
  }
}

main();
