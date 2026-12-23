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
  if (path.basename(requested) !== requested || !/^cleanup-[a-z0-9-]+-postman\.sql$/.test(requested)) {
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

// Discussion files declare fixtures as data. Their SQL body is never executed
// by this runner; the runner builds its own read-only preview and guarded delete.
function readDiscussionFixtures(filePath) {
  const lines = fs.readFileSync(filePath, "utf8").split(/\r?\n/);
  if (lines[0] !== "-- BEGIN DISCUSSION CLEANUP V1") return null;

  const end = lines.indexOf("-- END DISCUSSION CLEANUP V1");
  if (end < 2 || !lines.slice(1, end).every((line) => line.startsWith("-- "))) {
    throw new Error("Invalid discussion cleanup fixture declaration.");
  }

  const manifest = JSON.parse(lines.slice(1, end).map((line) => line.slice(3)).join("\n"));
  if (!Array.isArray(manifest.reviews) || manifest.reviews.length === 0 ||
      !Array.isArray(manifest.comments) || manifest.comments.length === 0) {
    throw new Error("Discussion cleanup must declare review and comment fixtures.");
  }

  const reviews = new Map();
  const pairs = new Set();
  for (const review of manifest.reviews) {
    if (!/^[a-z][a-z0-9]*$/.test(review.key) ||
        !Number.isInteger(review.memberId) || review.memberId < 1 ||
        !Number.isInteger(review.productId) || review.productId < 1 ||
        typeof review.reviewText !== "string" || !review.reviewText.startsWith("Postman CA1 ") ||
        reviews.has(review.key) || pairs.has(`${review.memberId}:${review.productId}`)) {
      throw new Error("Invalid or repeated discussion review fixture.");
    }
    reviews.set(review.key, review);
    pairs.add(`${review.memberId}:${review.productId}`);
  }

  const comments = new Map();
  for (const comment of manifest.comments) {
    const key = `${comment.review}:${comment.commentText}`;
    if (!reviews.has(comment.review) || !Number.isInteger(comment.memberId) ||
        comment.memberId < 1 || typeof comment.commentText !== "string" ||
        !comment.commentText.startsWith("Postman CA1 ") ||
        (comment.parentText !== null && typeof comment.parentText !== "string") ||
        comments.has(key)) {
      throw new Error("Invalid or repeated discussion comment fixture.");
    }
    comments.set(key, comment);
  }
  for (const comment of manifest.comments) {
    if (comment.parentText !== null &&
        (!comments.has(`${comment.review}:${comment.parentText}`) ||
         comment.parentText === comment.commentText)) {
      throw new Error("Discussion parent marker must identify another comment on the same review.");
    }
  }

  return { reviews, comments };
}

function checkDiscussionFixtures(rows, comments, fixtures) {
  const reviewKeyById = new Map();
  for (const row of rows) {
    const entry = [...fixtures.reviews.entries()].find(([, fixture]) =>
      row.member_id === fixture.memberId && row.product_id === fixture.productId);
    if (!entry || row.review_text !== entry[1].reviewText) {
      throw new Error("Fixture conflict: review marker or owner differs. Nothing was deleted.");
    }
    reviewKeyById.set(row.id, entry[0]);
  }

  const commentById = new Map(comments.map((comment) => [comment.id, comment]));
  const seen = new Set();
  for (const comment of comments) {
    const reviewKey = reviewKeyById.get(comment.review_id);
    const key = `${reviewKey}:${comment.comment_text}`;
    const fixture = fixtures.comments.get(key);
    if (!fixture || seen.has(key) || comment.member_id !== fixture.memberId ||
        comment.is_deleted !== false || comment.deleted_at !== null) {
      throw new Error("Fixture conflict: unexpected or changed comment. Nothing was deleted.");
    }
    seen.add(key);

    if (fixture.parentText === null) {
      if (comment.parent_comment_id !== null) {
        throw new Error("Fixture conflict: comment parent differs. Nothing was deleted.");
      }
    } else {
      const parent = commentById.get(comment.parent_comment_id);
      const parentFixture = fixtures.comments.get(`${reviewKey}:${fixture.parentText}`);
      if (!parent || parent.review_id !== comment.review_id ||
          parent.comment_text !== fixture.parentText ||
          parent.member_id !== parentFixture.memberId) {
        throw new Error("Fixture conflict: comment parent differs. Nothing was deleted.");
      }
    }
  }
}

async function cleanupDiscussion(client, fixtures, confirmed, fileName) {
  await client.query(confirmed ? "BEGIN" : "BEGIN READ ONLY");
  const reviewFixtures = [...fixtures.reviews.values()];
  const conditions = reviewFixtures.map((_, index) =>
    `(r.member_id = $${index * 2 + 1} AND r.product_id = $${index * 2 + 2})`).join(" OR ");
  const parameters = reviewFixtures.flatMap((review) => [review.memberId, review.productId]);
  const reviewSql = `SELECT r.id, r.member_id, r.product_id, r.review_text ` +
    `FROM public.review AS r WHERE ${conditions} ORDER BY r.id` +
    (confirmed ? " FOR UPDATE" : "");
  const reviews = (await client.query(reviewSql, parameters)).rows;
  const ids = reviews.map((review) => review.id);
  const commentSql = `SELECT c.id, c.review_id, c.member_id, c.parent_comment_id, ` +
    `c.comment_text, c.is_deleted, c.deleted_at FROM public.comment AS c ` +
    `WHERE c.review_id = ANY($1::INTEGER[]) ORDER BY c.id` +
    (confirmed ? " FOR UPDATE" : "");
  const comments = (await client.query(commentSql, [ids])).rows;

  for (const review of reviews) {
    const fixture = reviewFixtures.find((item) => item.memberId === review.member_id &&
      item.productId === review.product_id);
    console.log(`Review ${review.id}: member ${review.member_id}, product ${review.product_id}, ` +
      `marker ${fixture && review.review_text === fixture.reviewText ? "matches" : "CONFLICT"}.`);
  }
  console.log(`Preview: ${reviews.length} review(s), ${comments.length} comment(s).`);
  checkDiscussionFixtures(reviews, comments, fixtures);

  if (!confirmed) {
    await client.query("ROLLBACK");
    console.log(`No deletion performed. To clean these fixtures, run: npm run api:cleanup -- ${fileName} --confirm`);
    return;
  }

  let deleted = 0;
  for (const review of reviews) {
    const fixture = reviewFixtures.find((item) => item.memberId === review.member_id &&
      item.productId === review.product_id);
    const result = await client.query(
      `DELETE FROM public.review WHERE id = $1 AND member_id = $2 ` +
        `AND product_id = $3 AND review_text = $4 RETURNING id`,
      [review.id, fixture.memberId, fixture.productId, fixture.reviewText]
    );
    if (result.rowCount !== 1) {
      throw new Error("Fixture changed during cleanup. Nothing was deleted.");
    }
    deleted += 1;
  }
  await client.query("COMMIT");
  console.log(`Deleted ${deleted} marked Postman review fixture(s) and their comments.`);
}

async function cleanupApi() {
  let client;
  try {
    const filePath = getCleanupFile();
    const discussion = readDiscussionFixtures(filePath);
    if (!discussion && !/-reviews?-postman\.sql$/.test(path.basename(filePath))) {
      throw new Error("Comment cleanup files require a DISCUSSION CLEANUP V1 fixture declaration.");
    }
    const cleanup = discussion ? null : readCleanupSql(filePath);
    client = await pool.connect();
    if (discussion) {
      await cleanupDiscussion(client, discussion, process.argv[3] === "--confirm", path.basename(filePath));
      return;
    }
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
