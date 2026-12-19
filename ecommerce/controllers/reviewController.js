const reviewModel = require("../models/reviewModel");

const createReview = async (req, res) => {
  const { productId, rating, reviewText } = req.body || {};

  try {
    // The member ID comes from verifyToken, never from the request body.
    const reviewId = await reviewModel.createReview(req.user.id, productId, rating, reviewText);
    return res.status(201).json({ success: true, reviewId });
  } catch (err) {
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
  }
};

module.exports = { createReview };
