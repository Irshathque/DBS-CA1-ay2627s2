const { query } = require("../config/database");

module.exports.createReview = function createReview(memberId, productId, rating, reviewText) {
  return query(
    "SELECT public.create_review($1, $2, $3, $4) AS review_id",
    [memberId, productId, rating, reviewText]
  ).then(function (result) {
    return result.rows[0].reviewId;
  });
};

module.exports.getReviews = function getReviews(memberId) {
  return query("SELECT * FROM public.get_reviews($1)", [memberId])
    .then(function (result) {
      return result.rows;
    });
};
