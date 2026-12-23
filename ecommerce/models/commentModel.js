const { query } = require("../config/database");

module.exports.createComment = function createComment(memberId, reviewId, commentText, parentCommentId) {
  return query(
    "SELECT public.create_comment($1, $2, $3, $4) AS comment_id",
    [memberId, reviewId, commentText, parentCommentId]
  ).then(function (result) {
    return result.rows[0].commentId;
  });
};

module.exports.getComments = function getComments(memberId, reviewId) {
  return query("SELECT * FROM public.get_comments($1, $2)", [memberId, reviewId])
    .then(function (result) {
      return result.rows;
    });
};

module.exports.deleteComment = function deleteComment(memberId, commentId) {
  return query("SELECT public.delete_comment($1, $2) AS comment_id", [memberId, commentId])
    .then(function (result) {
      return result.rows[0].commentId;
    });
};
