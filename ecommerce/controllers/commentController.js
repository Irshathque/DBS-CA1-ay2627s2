const commentModel = require("../models/commentModel");

module.exports.createComment = function (req, res) {
  const memberId = req.user.id;
  const { reviewId, commentText, parentCommentId = null } = req.body || {};

  return commentModel
    .createComment(memberId, reviewId, commentText, parentCommentId)
    .then(function (commentId) {
      return res.status(201).json({ success: true, commentId });
    })
    .catch(function (err) {
      if (err.code === "P0001") {
        return res.status(400).json({ success: false, message: err.message });
      }

      // PostgreSQL may reject a malformed ID before the function can validate it.
      if (err.code === "22P02" || err.code === "22003") {
        return res.status(400).json({
          success: false,
          message: "Invalid review or parent comment ID.",
        });
      }

      console.error(err);
      return res.status(500).json({ success: false, message: "Server error." });
    });
};

module.exports.getComments = function (req, res) {
  const memberId = req.user.id;
  const reviewId = req.params.reviewId;

  return commentModel
    .getComments(memberId, reviewId)
    .then(function (comments) {
      return res.status(200).json({ success: true, comments });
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

module.exports.deleteComment = function (req, res) {
  const memberId = req.user.id;
  const commentId = req.params.commentId;

  return commentModel
    .deleteComment(memberId, commentId)
    .then(function (deletedCommentId) {
      return res.status(200).json({ success: true, commentId: deletedCommentId });
    })
    .catch(function (err) {
      if (err.code === "P0001") {
        return res.status(400).json({ success: false, message: err.message });
      }

      if (err.code === "22P02" || err.code === "22003") {
        return res.status(400).json({ success: false, message: "Invalid comment ID." });
      }

      console.error(err);
      return res.status(500).json({ success: false, message: "Server error." });
    });
};
