const reviewModel = require("../models/reviewModel");

module.exports.createReview = function (req, res) {
  const { productId, rating, reviewText } = req.body || {};
  // The member ID comes from verifyToken, never from the request body.
  const memberId = req.user.id;

  return reviewModel
    .createReview(memberId, productId, rating, reviewText)
    .then(function (reviewId) {
      return res.status(201).json({ success: true, reviewId });
    })
    .catch(function (err) {
      if (err.code === "RV001") {
        return res.status(409).json({ success: false, message: err.message });
      }

      if (err.code === "P0001") {
        return res.status(400).json({ success: false, message: err.message });
      }

      // PostgreSQL may reject a malformed value before the function can validate it.
      if (err.code === "22P02" || err.code === "22003") {
        return res.status(400).json({ success: false, message: "Invalid product ID or rating." });
      }

      console.error(err);
      return res.status(500).json({ success: false, message: "Server error." });
    });
};

module.exports.getReviews = function (req, res) {
  const memberId = req.user.id;

  return reviewModel
    .getReviews(memberId)
    .then(function (reviews) {
      return res.status(200).json({ success: true, reviews });
    })
    .catch(function (err) {
      if (err.code === "P0001") {
        return res.status(400).json({ success: false, message: err.message });
      }

      console.error(err);
      return res.status(500).json({ success: false, message: "Server error." });
    });
};

module.exports.updateReview = function (req, res) {
  const memberId = req.user.id;
  const reviewId = req.params.reviewId;
  const { rating, reviewText } = req.body || {};

  return reviewModel
    .updateReview(memberId, reviewId, rating, reviewText)
    .then(function (updatedReviewId) {
      return res.status(200).json({ success: true, reviewId: updatedReviewId });
    })
    .catch(function (err) {
      if (err.code === "P0001") {
        return res.status(400).json({ success: false, message: err.message });
      }

      if (err.code === "22P02" || err.code === "22003") {
        return res.status(400).json({ success: false, message: "Invalid review ID or rating." });
      }

      console.error(err);
      return res.status(500).json({ success: false, message: "Server error." });
    });
};

module.exports.deleteReview = function (req, res) {
  const memberId = req.user.id;
  const reviewId = req.params.reviewId;

  return reviewModel
    .deleteReview(memberId, reviewId)
    .then(function (deletedReviewId) {
      return res.status(200).json({ success: true, reviewId: deletedReviewId });
    })
    .catch(function (err) {
      if (err.code === "P0001") {
        return res.status(400).json({ success: false, message: err.message });
      }

      if (err.code === "22P02" || err.code === "22003") {
        return res.status(400).json({ success: false, message: "Invalid review ID." });
      }

      console.error(err);
      return res.status(500).json({ success: false, message: "Server error." });
    });
};

module.exports.getProductReviews = function (req, res) {
  const memberId = req.user.id;
  const productId = req.params.productId;

  return reviewModel
    .getProductReviews(memberId, productId)
    .then(function (reviews) {
      return res.status(200).json({ success: true, reviews });
    })
    .catch(function (err) {
      if (err.code === "P0001") {
        return res.status(400).json({ success: false, message: err.message });
      }

      if (err.code === "22P02" || err.code === "22003") {
        return res.status(400).json({ success: false, message: "Invalid product ID." });
      }

      console.error(err);
      return res.status(500).json({ success: false, message: "Server error." });
    });
};
