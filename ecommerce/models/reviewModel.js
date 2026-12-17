const { query } = require("../config/database");

const createReview = async (memberId, productId, rating, reviewText) => {
  const result = await query(
    "SELECT public.create_review($1, $2, $3, $4) AS review_id",
    [memberId, productId, rating, reviewText]
  );
  return result.rows[0].reviewId;
};

module.exports = { createReview };
