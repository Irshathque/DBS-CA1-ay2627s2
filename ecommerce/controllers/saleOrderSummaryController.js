const saleOrderSummaryModel = require("../models/saleOrderSummaryModel");

module.exports.getSaleOrderSummary = function (req, res) {
  const {
    startDate = null,
    endDate = null,
    productCategory = null,
    gender = null,
    orderStatus = null,
    sortBy = null,
  } = req.query;

  return saleOrderSummaryModel
    .getSaleOrderSummary(startDate, endDate, productCategory, gender, orderStatus, sortBy)
    .then(function ({ rows, summary }) {
      return res.status(200).json({ success: true, rows, summary });
    })
    .catch(function (err) {
      if (err.code === "P0001") {
        return res.status(400).json({ success: false, message: err.message });
      }

      if (err.code === "22007" || err.code === "22008" || err.code === "22P02") {
        return res.status(400).json({ success: false, message: "Invalid start or end date." });
      }

      console.error(err);
      return res.status(500).json({ success: false, message: "Server error." });
    });
};
