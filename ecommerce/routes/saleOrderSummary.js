const express = require("express");
const router = express.Router();
const saleOrderSummaryController = require("../controllers/saleOrderSummaryController");
const { verifyToken, verifyAdmin } = require("../middleware/auth");

router.get("/", verifyToken, verifyAdmin, saleOrderSummaryController.getSaleOrderSummary);

module.exports = router;
