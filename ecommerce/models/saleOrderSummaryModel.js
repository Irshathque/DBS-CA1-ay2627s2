const { query } = require("../config/database");

module.exports.getSaleOrderSummary = function getSaleOrderSummary(
  startDate,
  endDate,
  productCategory,
  gender,
  orderStatus,
  sortBy
) {
  return query(
    "SELECT public.get_sale_order_summary($1, $2, $3, $4, $5, $6) AS sale_order_summary",
    [startDate, endDate, productCategory, gender, orderStatus, sortBy]
  ).then(function (result) {
    return result.rows[0].saleOrderSummary;
  });
};
