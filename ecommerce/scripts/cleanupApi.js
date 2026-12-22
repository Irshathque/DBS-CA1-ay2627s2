const fs = require("fs");
const path = require("path");

require("dotenv").config({ path: path.join(__dirname, "..", ".env") });
const { pool } = require("../config/database");

const cleanupDir = path.join(__dirname, "..", "postman", "cleanup");

function getCleanupFile() {
  const requested = process.argv[2];
  if (!requested || process.argv.length > 4 || (process.argv[3] && process.argv[3] !== "--confirm")) {
    throw new Error("Use: npm run api:cleanup -- <cleanup-file.sql> [--confirm]");
  }
  if (path.basename(requested) !== requested || !requested.endsWith(".sql")) {
    throw new Error("Select a SQL file from postman/cleanup/.");
  }
  const filePath = path.join(cleanupDir, requested);
  if (!fs.existsSync(filePath) || !fs.lstatSync(filePath).isFile()) {
    throw new Error(`Cleanup file not found in postman/cleanup/: ${requested}`);
  }
  return filePath;
}

function readCleanupSql(filePath) {
  const sql = fs.readFileSync(filePath, "utf8").replace(/--[^\r\n]*/g, "");
  const deleteStart = sql.search(/\bDELETE\s+FROM\s+public\.review\b/i);
  if (deleteStart < 0) throw new Error("Cleanup SQL must delete only a marked review.");

  const previewSql = sql.slice(0, deleteStart).trim();
  const deleteSql = sql.slice(deleteStart).trim();
  const fixturePattern = /\br\.member_id\s*=\s*(\d+)\s+AND\s+r\.product_id\s*=\s*(\d+)\s+AND\s+r\.review_text\s*=\s*'((?:''|[^'])*)'/gi;
  const fixtures = Array.from(deleteSql.matchAll(fixturePattern), (match) => ({
    memberId: Number(match[1]),
    productId: Number(match[2]),
    marker: match[3].replace(/''/g, "'"),
  }));

  if (!/^SELECT\b/i.test(previewSql) || !/;\s*$/.test(previewSql) ||
      !/^DELETE\s+FROM\s+public\.review\b/i.test(deleteSql) || !/RETURNING\b/i.test(deleteSql) ||
      !/NOT\s+EXISTS\s*\(\s*SELECT\s+1\s+FROM\s+public\.comment\b/i.test(deleteSql) ||
      fixtures.length === 0 ||
      (deleteSql.match(/\br\.member_id\s*=/gi) || []).length !== fixtures.length ||
      (deleteSql.match(/\br\.product_id\s*=/gi) || []).length !== fixtures.length ||
      (deleteSql.match(/\br\.review_text\s*=/gi) || []).length !== fixtures.length ||
      (previewSql.match(/;/g) || []).length !== 1 || (deleteSql.match(/;/g) || []).length !== 1) {
    throw new Error("Cleanup SQL must contain one preview SELECT and one guarded DELETE with RETURNING.");
  }

  return { previewSql, deleteSql, fixtures };
}

function matchesFixtures(rows, fixtures) {
  const matched = new Set();
  for (const row of rows) {
    const index = fixtures.findIndex((fixture) =>
      row.member_id === fixture.memberId && row.product_id === fixture.productId &&
      row.review_text === fixture.marker);
    if (index < 0 || matched.has(index)) return false;
    matched.add(index);
  }
  return true;
}

async function cleanupApi() {
  let client;
  try {
    const filePath = getCleanupFile();
    const cleanup = readCleanupSql(filePath);
    client = await pool.connect();
    await client.query("BEGIN");

    const preview = await client.query(cleanup.previewSql);
    if (preview.rows.length === 0) {
      console.log("No review exists for these test fixtures. Nothing was deleted.");
    } else if (!matchesFixtures(preview.rows, cleanup.fixtures)) {
      throw new Error("Fixture conflict: an existing review does not match the Postman test marker. Nothing was deleted.");
    } else if (process.argv[3] !== "--confirm") {
      console.log(`Test review(s) ${preview.rows.map((row) => row.id).join(", ")} match the cleanup markers. No deletion was performed.`);
      console.log(`To delete these test reviews, run: npm run api:cleanup -- ${path.basename(filePath)} --confirm`);
    } else {
      const deleted = await client.query(cleanup.deleteSql);
      const previewIds = new Set(preview.rows.map((row) => row.id));
      if (deleted.rows.length !== preview.rows.length ||
          !matchesFixtures(deleted.rows, cleanup.fixtures) ||
          !deleted.rows.every((row) => previewIds.has(row.id))) {
        throw new Error("Cleanup did not delete exactly the marked reviews. They may have comments or changed since preview.");
      }
      console.log(`Deleted Postman test review(s) ${deleted.rows.map((row) => row.id).join(", ")}.`);
    }

    await client.query("COMMIT");
  } catch (err) {
    if (client) {
      try { await client.query("ROLLBACK"); } catch (rollbackError) {
        console.error(`Rollback failed: ${rollbackError.message}`);
      }
    }
    console.error(`API cleanup failed: ${err.message}`);
    process.exitCode = 1;
  } finally {
    if (client) client.release();
    await pool.end();
  }
}

cleanupApi();
