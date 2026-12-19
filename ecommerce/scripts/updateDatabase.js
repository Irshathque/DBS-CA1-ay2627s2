const fs = require("fs");
const path = require("path");

require("dotenv").config({ path: path.join(__dirname, "..", ".env") });
const { pool } = require("../config/database");

const sqlDir = path.join(__dirname, "..", "sql");
const updatePattern = /_(functions|procedures)\.sql$/;

function getUpdateFiles() {
  const requested = process.argv[2];
  if (process.argv.length > 3) throw new Error("Specify only one SQL filename.");

  if (requested) {
    if (path.basename(requested) !== requested || !updatePattern.test(requested)) {
      throw new Error("Select a function or procedure SQL file from sql/.");
    }
    const filePath = path.join(sqlDir, requested);
    if (!fs.existsSync(filePath) || !fs.lstatSync(filePath).isFile()) {
      throw new Error(`SQL file not found in sql/: ${requested}`);
    }
    return [requested];
  }

  const files = fs.readdirSync(sqlDir, { withFileTypes: true })
    .filter((entry) => entry.isFile() && updatePattern.test(entry.name))
    .map((entry) => entry.name)
    .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  if (files.length === 0) throw new Error("No function or procedure SQL files found in sql/.");
  return files;
}

async function updateDatabase() {
  let client;

  try {
    const updateFiles = getUpdateFiles();
    client = await pool.connect();
    await client.query("BEGIN");

    for (const file of updateFiles) {
      try {
        const sql = fs.readFileSync(path.join(sqlDir, file), "utf8");
        await client.query(sql);
        console.log(`PASS: ${file}`);
      } catch (err) {
        console.error(`FAIL: ${file}: ${err.message}`);
        throw err;
      }
    }

    await client.query("COMMIT");
    console.log(`Database update complete: ${updateFiles.length} file(s) applied.`);
  } catch (err) {
    if (client) {
      try {
        await client.query("ROLLBACK");
      } catch (rollbackError) {
        console.error(`Rollback failed: ${rollbackError.message}`);
      }
    }
    console.error(`Database update failed: ${err.message}`);
    process.exitCode = 1;
  } finally {
    if (client) client.release();
    await pool.end();
  }
}

updateDatabase();
