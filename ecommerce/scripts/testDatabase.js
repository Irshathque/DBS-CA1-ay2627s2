const fs = require("fs");
const path = require("path");

require("dotenv").config({ path: path.join(__dirname, "..", ".env") });
const { pool } = require("../config/database");

const sqlDir = path.join(__dirname, "..", "sql");
const testPattern = /_tests\.sql$/;
const summaryPattern = /TEST SUMMARY:\s*(\d+) passed,\s*(\d+) failed$/;

function getTestFiles() {
  const requested = process.argv[2];
  if (process.argv.length > 3) throw new Error("Specify only one SQL filename.");

  if (requested) {
    if (path.basename(requested) !== requested || !testPattern.test(requested)) {
      throw new Error("Select a test SQL file from sql/.");
    }
    const filePath = path.join(sqlDir, requested);
    if (!fs.existsSync(filePath) || !fs.lstatSync(filePath).isFile()) {
      throw new Error(`SQL file not found in sql/: ${requested}`);
    }
    return [requested];
  }

  const files = fs.readdirSync(sqlDir, { withFileTypes: true })
    .filter((entry) => entry.isFile() && testPattern.test(entry.name))
    .map((entry) => entry.name)
    .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  if (files.length === 0) throw new Error("No test SQL files found in sql/.");
  return files;
}

async function testDatabase() {
  let files;
  try {
    files = getTestFiles();
  } catch (err) {
    console.error(`Database test selection failed: ${err.message}`);
    process.exitCode = 1;
    await pool.end();
    return;
  }

  let client;
  let failedSuites = 0;
  let totalPassed = 0;
  let totalFailed = 0;

  try {
    client = await pool.connect();

    for (const file of files) {
      const notices = [];
      const onNotice = (notice) => {
        notices.push(notice.message);
        console.log(`[${file}] ${notice.message}`);
      };
      console.log(`Running ${file}...`);
      client.on("notice", onNotice);

      try {
        const sql = fs.readFileSync(path.join(sqlDir, file), "utf8");
        if (!/^\s*BEGIN\s*;/m.test(sql) || !/ROLLBACK\s*;\s*$/.test(sql)) {
          throw new Error("Test SQL must begin a transaction and end with ROLLBACK");
        }
        await client.query(sql);

        const summaries = notices.map((message) => message.match(summaryPattern)).filter(Boolean);
        const passNotices = notices.filter((message) => message.startsWith("PASS:")).length;
        const failNotices = notices.filter((message) => message.startsWith("FAIL:")).length;

        if (summaries.length !== 1) {
          throw new Error("Missing or repeated test summary");
        }

        const passed = Number(summaries[0][1]);
        const failed = Number(summaries[0][2]);
        totalPassed += passed;
        totalFailed += failed;

        if (failed > 0 || failNotices > 0 || passed !== passNotices || failed !== failNotices) {
          failedSuites += 1;
          console.error(`FAIL: ${file}: ${passed} passed, ${failed} failed (${passNotices} PASS and ${failNotices} FAIL notices).`);
        } else {
          console.log(`PASS: ${file}: ${passed} passed, 0 failed.`);
        }
      } catch (err) {
        failedSuites += 1;
        console.error(`FAIL: ${file}: ${err.message}`);
        // If the SQL stopped inside BEGIN, clear its aborted transaction.
        try {
          await client.query("ROLLBACK");
        } catch (rollbackError) {
          console.error(`Rollback failed: ${rollbackError.message}`);
        }
      } finally {
        client.removeListener("notice", onNotice);
      }
    }
  } catch (err) {
    failedSuites += 1;
    console.error(`Database test connection failed: ${err.message}`);
  } finally {
    if (client) client.release();
    await pool.end();
  }

  console.log(`Overall summary: ${totalPassed} passed, ${totalFailed} failed; ${failedSuites} suite(s) failed.`);
  if (failedSuites > 0 || totalFailed > 0) process.exitCode = 1;
}

testDatabase();
