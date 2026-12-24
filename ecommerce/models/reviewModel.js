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

module.exports.updateReview = function updateReview(memberId, reviewId, rating, reviewText) {
  return query(
    "SELECT public.update_review($1, $2, $3, $4) AS review_id",
    [memberId, reviewId, rating, reviewText]
  ).then(function (result) {
    return result.rows[0].reviewId;
  });
};

module.exports.deleteReview = function deleteReview(memberId, reviewId) {
  return query(
    "SELECT public.delete_review($1, $2) AS review_id",
    [memberId, reviewId]
  ).then(function (result) {
    return result.rows[0].reviewId;
  });
};

module.exports.getProductReviews = function getProductReviews(memberId, productId) {
  return query("SELECT * FROM public.get_product_reviews($1, $2)", [memberId, productId])
    .then(function (result) {
      return result.rows;
    });
};
