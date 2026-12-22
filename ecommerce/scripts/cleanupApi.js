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
  const marker = deleteSql.match(/\br\.review_text\s*=\s*'((?:''|[^'])*)'/i);
  const member = deleteSql.match(/\br\.member_id\s*=\s*(\d+)/i);
  const product = deleteSql.match(/\br\.product_id\s*=\s*(\d+)/i);

  if (!/^SELECT\b/i.test(previewSql) || !/;\s*$/.test(previewSql) ||
      !/^DELETE\s+FROM\s+public\.review\b/i.test(deleteSql) || !/RETURNING\b/i.test(deleteSql) ||
      !/NOT\s+EXISTS\s*\(\s*SELECT\s+1\s+FROM\s+public\.comment\b/i.test(deleteSql) ||
      !marker || !member || !product ||
      (previewSql.match(/;/g) || []).length !== 1 || (deleteSql.match(/;/g) || []).length !== 1) {
    throw new Error("Cleanup SQL must contain one preview SELECT and one guarded DELETE with RETURNING.");
  }

  return {
    previewSql,
    deleteSql,
    marker: marker[1].replace(/''/g, "'"),
    memberId: Number(member[1]),
    productId: Number(product[1]),
  };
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
      console.log("No review exists for this test fixture. Nothing was deleted.");
    } else if (preview.rows.length !== 1 ||
        preview.rows[0].member_id !== cleanup.memberId ||
        preview.rows[0].product_id !== cleanup.productId ||
        preview.rows[0].review_text !== cleanup.marker) {
      throw new Error("Fixture conflict: an existing review does not match the Postman test marker. Nothing was deleted.");
    } else if (process.argv[3] !== "--confirm") {
      console.log(`Test review ${preview.rows[0].id} matches the cleanup marker. No deletion was performed.`);
      console.log(`To delete it, run: npm run api:cleanup -- ${path.basename(filePath)} --confirm`);
    } else {
      const deleted = await client.query(cleanup.deleteSql);
      if (deleted.rows.length !== 1) {
        throw new Error("Cleanup did not delete the marked review. It may have comments or changed since preview.");
      }
      console.log(`Deleted Postman test review ${deleted.rows[0].id}.`);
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
