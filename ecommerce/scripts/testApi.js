const fs = require("fs");
const path = require("path");
const newman = require("newman");
const jwt = require("jsonwebtoken");

require("dotenv").config({ path: path.join(__dirname, "..", ".env") });
require("dotenv").config({ path: path.join(__dirname, "..", ".env.api") });

const collectionDir = path.join(__dirname, "..", "postman", "collections");
const collectionPattern = /\.postman_collection\.json$/;
const credentialNames = {
  username: "API_USERNAME",
  password: "API_PASSWORD",
  adminUsername: "API_ADMIN_USERNAME",
  adminPassword: "API_ADMIN_PASSWORD",
  mikeUsername: "API_MIKE_USERNAME",
  mikePassword: "API_MIKE_PASSWORD",
  janetUsername: "API_JANET_USERNAME",
  janetPassword: "API_JANET_PASSWORD",
  sarahUsername: "API_SARAH_USERNAME",
  sarahPassword: "API_SARAH_PASSWORD",
  emilyUsername: "API_EMILY_USERNAME",
  emilyPassword: "API_EMILY_PASSWORD",
  ryanUsername: "API_RYAN_USERNAME",
  ryanPassword: "API_RYAN_PASSWORD",
};

function getCollectionFiles() {
  const requested = process.argv[2];
  if (process.argv.length > 3) throw new Error("Specify only one collection filename.");

  if (requested) {
    if (path.basename(requested) !== requested || !collectionPattern.test(requested)) {
      throw new Error("Select a .postman_collection.json file from postman/collections/.");
    }
    const filePath = path.join(collectionDir, requested);
    if (!fs.existsSync(filePath) || !fs.lstatSync(filePath).isFile()) {
      throw new Error(`Collection not found in postman/collections/: ${requested}`);
    }
    return [requested];
  }

  const files = fs.readdirSync(collectionDir, { withFileTypes: true })
    .filter((entry) => entry.isFile() && collectionPattern.test(entry.name))
    .map((entry) => entry.name)
    .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  if (files.length === 0) throw new Error("No Postman collections found in postman/collections/.");
  return files;
}

function getBaseUrl() {
  const value = (process.env.API_BASE_URL || `http://localhost:${process.env.PORT || 3000}`).replace(/\/+$/, "");
  const url = new URL(value);
  if (!["http:", "https:"].includes(url.protocol) || url.username || url.password) {
    throw new Error("API_BASE_URL must be an HTTP(S) URL without embedded credentials.");
  }
  return value;
}

function getVariables(collection, baseUrl) {
  const variables = [{ key: "baseUrl", value: baseUrl }];
  const names = new Set((collection.variable || []).map((variable) => variable.key));

  for (const [variable, environmentName] of Object.entries(credentialNames)) {
    if (!names.has(variable)) continue;
    const value = process.env[environmentName];
    if (!value) throw new Error(`Set ${environmentName} in .env.api or the environment.`);
    variables.push({ key: variable, value });
  }
  if (names.has("expiredToken")) {
    if (!process.env.JWT_SECRET) throw new Error("Set JWT_SECRET in .env to test expired tokens.");
    variables.push({ key: "expiredToken", value: jwt.sign({ id: 2 }, process.env.JWT_SECRET, { expiresIn: -1 }) });
  }
  return variables;
}

function countRequests(items) {
  return items.reduce((total, item) => total + (item.request ? 1 : countRequests(item.item || [])), 0);
}

async function checkServer(baseUrl) {
  try {
    const response = await fetch(`${baseUrl}/auth/login`, { signal: AbortSignal.timeout(5000) });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
  } catch (err) {
    throw new Error(`Application server is unavailable at ${baseUrl}. Start it with npm start.`);
  }
}

function runCollection(file, collection, variables) {
  return new Promise((resolve, reject) => {
    let requests = 0;
    let assertions = 0;
    let failedAssertions = 0;
    let requestErrors = 0;

    try {
      const run = newman.run({
        collection,
        envVar: variables,
        reporters: [],
        timeout: 180000,
        timeoutRequest: 10000,
        timeoutScript: 10000,
      }, (err, summary) => {
        const expected = countRequests(collection.item || []);
        const completed = summary?.run?.executions?.length || 0;
        const failures = summary?.run?.failures?.length || 0;
        const failed = Boolean(err || summary?.error || !summary?.run ||
          requests !== expected || completed !== expected || failures > 0 ||
          requestErrors > 0 || failedAssertions > 0);

        if (err || summary?.error) {
          console.error(`FAIL: ${file}: Newman could not complete the collection.`);
        }
        if (requests !== expected || completed !== expected) {
          console.error(`FAIL: ${file}: expected ${expected} requests, received ${requests} (${completed} completed).`);
        }
        if (failures > 0 && failedAssertions === 0 && requestErrors === 0) {
          console.error(`FAIL: ${file}: ${failures} script or collection failure(s).`);
        }
        console.log(`${failed ? "FAIL" : "PASS"}: ${file}: ${requests}/${expected} requests, ` +
          `${assertions - failedAssertions} assertions passed, ${failedAssertions} assertions failed.`);
        resolve({ failed, requests, assertions, failedAssertions });
      });

      run.on("request", (err, event) => {
        requests += 1;
        if (err || !event.response) requestErrors += 1;
        const status = event.response ? `HTTP ${event.response.code}` : "request error";
        console.log(`  ${err || !event.response ? "FAIL" : "PASS"} request: ${event.item.name} (${status})`);
      });
      run.on("assertion", (err, event) => {
        assertions += 1;
        if (err || event.skipped) failedAssertions += 1;
        console.log(`    ${err || event.skipped ? "FAIL" : "PASS"} assertion: ${event.assertion}`);
      });
    } catch (err) {
      reject(err);
    }
  });
}

async function testApi() {
  let failedSuites = 0;
  let totalRequests = 0;
  let totalAssertions = 0;
  let totalFailedAssertions = 0;

  try {
    const files = getCollectionFiles();
    const baseUrl = getBaseUrl();
    await checkServer(baseUrl);

    for (const file of files) {
      console.log(`Running ${file}...`);
      try {
        const collection = JSON.parse(fs.readFileSync(path.join(collectionDir, file), "utf8"));
        const variables = getVariables(collection, baseUrl);
        const result = await runCollection(file, collection, variables);
        totalRequests += result.requests;
        totalAssertions += result.assertions;
        totalFailedAssertions += result.failedAssertions;
        if (result.failed) failedSuites += 1;
      } catch (err) {
        failedSuites += 1;
        console.error(`FAIL: ${file}: ${err.message}`);
      }
    }
  } catch (err) {
    failedSuites += 1;
    console.error(`API test setup failed: ${err.message}`);
  }

  console.log(`Overall summary: ${totalRequests} requests, ${totalAssertions - totalFailedAssertions} assertions passed, ` +
    `${totalFailedAssertions} assertions failed; ${failedSuites} collection(s) failed.`);
  if (failedSuites > 0 || totalFailedAssertions > 0) process.exitCode = 1;
}

testApi();
