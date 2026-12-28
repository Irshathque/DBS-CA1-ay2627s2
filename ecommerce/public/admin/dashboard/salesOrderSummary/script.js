// Basic instructions are provided to guide students.
// Students are required to implement any additional code deem necessary
// for their app to work.
let latestSummaryRows = [];
let summaryRequestId = 0;
const genderLabels = { M: "Male", F: "Female" };
const orderStatuses = {
  COMPLETED: { label: "Completed", className: "status-completed" },
  PACKING: { label: "Packing", className: "status-packing" },
  CANCELLED: { label: "Cancelled", className: "status-cancelled" },
};

document.addEventListener("DOMContentLoaded", async () => {
  // Redirect non-admins away
  if (!requireAuth(1)) return;
  if (!await loadComponents()) return;

  displayUsername("Admin");

  // Set default date range: last 6 months to today
  // The summary now starts without a date restriction.
  setDefaultFilters();
  await loadSummary();
});

function setDefaultFilters() {
  document.getElementById("startDate").value = "";
  document.getElementById("endDate").value = "";
  document.getElementById("productCategory").value = "";
  document.getElementById("genderFilter").value = "";
  document.getElementById("statusFilter").value = "";
  document.getElementById("sortBy").value = "order_date";
}

// =============================================================
// TODO: Implement this function to load the sales order summary
// This function should:
// 1. Read the filter values from the form
// 2. Send a GET request to the API endpoint with the filters
// 3. Display the results in the table 
// 4. Update the stat cards with the summary data
// =============================================================
async function loadSummary() {
// TODO: Students to implement this function  
  const requestId = ++summaryRequestId;
  const table = document.getElementById("summaryTable");
  const resultCount = document.getElementById("resultCount");
  const filters = {
    startDate: document.getElementById("startDate").value,
    endDate: document.getElementById("endDate").value,
    productCategory: document.getElementById("productCategory").value,
    gender: document.getElementById("genderFilter").value,
    orderStatus: document.getElementById("statusFilter").value,
    sortBy: document.getElementById("sortBy").value,
  };
  const params = new URLSearchParams();
  for (const [name, value] of Object.entries(filters)) {
    if (value !== "") params.set(name, value);
  }

  const query = params.toString();
  const endpoint = "/api/admin/dashboard/salesOrderSummary";
  latestSummaryRows = [];
  document.querySelector(".btn-export").disabled = true;
  resetStatCards();
  hideMessage();
  table.setAttribute("aria-busy", "true");
  resultCount.textContent = "Loading sales order summary...";
  showTablePlaceholder("Loading sales order summary...", "loading-row");

  try {
    const response = await fetch(query ? `${endpoint}?${query}` : endpoint, {
      headers: getAuthHeaders(),
    });
    if (requestId !== summaryRequestId) return;
    if (handleAuthError(response)) {
      showSummaryFailure();
      return;
    }

    const data = await response.json().catch(() => null);
    if (requestId !== summaryRequestId) return;
    if (!response.ok || data?.success !== true || !Array.isArray(data.rows) ||
        !data.summary || typeof data.summary !== "object" || Array.isArray(data.summary)) {
      const message = response.status === 400 && typeof data?.message === "string"
        ? data.message
        : "Could not load the sales order summary. Please try again.";
      showSummaryFailure();
      showMessage(message, "error");
      return;
    }

    renderTable(data.rows);
    updateStatCards(data.summary);
    latestSummaryRows = data.rows;
    document.querySelector(".btn-export").disabled = latestSummaryRows.length === 0;
  } catch (err) {
    if (requestId === summaryRequestId) {
      showSummaryFailure();
      showMessage("Could not reach the server. Please try again.", "error");
    }
  } finally {
    if (requestId === summaryRequestId) {
      table.setAttribute("aria-busy", "false");
    }
  }
}

// =============================================================
// TODO: Implement this function to render the table
// This function should:
// 1. Accept an array of rows as a parameter
// 2. Loop through the rows and generate HTML table rows
// 3. Dispaly the rows in the table body
// =============================================================
function renderTable(rows) {
// TODO: Students to implement this function
  const body = document.getElementById("summaryTableBody");
  const resultCount = document.getElementById("resultCount");
  const itemLabel = rows.length === 1 ? "order item" : "order items";
  resultCount.textContent = `${rows.length} ${itemLabel} shown`;

  if (rows.length === 0) {
    showTablePlaceholder("No matching sales orders.");
    return;
  }

  body.replaceChildren();

  for (const row of rows) {
    const tr = document.createElement("tr");
    const values = [
      row.orderId, formatOrderDate(row.orderDate), row.customerName,
      Object.hasOwn(genderLabels, row.gender) ? genderLabels[row.gender] : null,
      row.productName, row.productCategory, row.quantity,
      formatCurrency(row.unitPrice), formatCurrency(row.totalAmount),
    ];
    for (const value of values) {
      const cell = document.createElement("td");
      cell.textContent = value ?? "—";
      tr.appendChild(cell);
    }

    const statusCell = document.createElement("td");
    const status = getOrderStatus(row.status);
    if (status) {
      const badge = document.createElement("span");
      badge.className = `status-badge ${status.className}`;
      badge.textContent = status.label;
      statusCell.appendChild(badge);
    } else {
      statusCell.textContent = row.status ?? "—";
    }
    tr.appendChild(statusCell);
    body.appendChild(tr);
  }
}

function getOrderStatus(status) {
  return Object.hasOwn(orderStatuses, status) ? orderStatuses[status] : null;
}

function formatOrderDate(value) {
  // Use UTC for parsing and formatting so the stored wall-clock time stays intact.
  if (typeof value !== "string") return "—";
  const date = new Date(`${value}Z`);
  if (Number.isNaN(date.getTime())) return "—";
  return date.toLocaleString("en-SG", {
    timeZone: "UTC",
    day: "numeric",
    month: "short",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
}

function formatCurrency(value) {
  if (!Number.isFinite(value)) return "-";
  return `S$${value.toLocaleString("en-SG", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`;
}

function showTablePlaceholder(message, rowClass = "") {
  const row = document.createElement("tr");
  row.className = rowClass;
  const cell = document.createElement("td");
  cell.colSpan = 10;
  cell.className = "table-placeholder";
  cell.textContent = message;
  row.appendChild(cell);
  document.getElementById("summaryTableBody").replaceChildren(row);
}

function showSummaryFailure() {
  resetStatCards();
  document.getElementById("resultCount").textContent = "No data loaded";
  showTablePlaceholder("Sales order summary could not be loaded.");
}

// =============================================================
// TODO: Implement this function to update the stat cards
// This function should:
// 1. Accept an array of rows as a parameter
// 2. Calculate the total orders, total revenue, total customers
//    and average order value 
// 3. Display the values in the stat cards
// =============================================================
function updateStatCards(summary) {
// TODO: Students to implement this function
  document.getElementById("statTotalOrders").textContent = formatCount(summary.totalOrders);
  document.getElementById("statTotalRevenue").textContent = formatCurrency(summary.totalRevenue);
  document.getElementById("statTotalCustomers").textContent = formatCount(summary.totalCustomers);
  document.getElementById("statAvgOrder").textContent = formatCurrency(summary.averageOrderValue);
}

function formatCount(value) {
  return Number.isFinite(value) ? value.toLocaleString("en-SG") : "-";
}

function resetStatCards() {
  updateStatCards({});
}

function clearTable() {
  const tbody = document.getElementById("summaryTableBody");
  const countEl = document.getElementById("resultCount");
  countEl.textContent = "No data loaded";
  tbody.innerHTML = `
    <tr>
      <td colspan="10" class="table-placeholder">
        <div class="placeholder-content">
          <div class="placeholder-icon">📊</div>
          <p>Use the filters above and click <strong>Search</strong> to load data.</p>
        </div>
      </td>
    </tr>`;

  // Reset stat cards
  resetStatCards();
}

function resetFilters() {
  setDefaultFilters();
  return loadSummary();
}

// =============================================================
// TODO: Implement this function to export the table as CSV
// This function should:
// 1. Read the table rows from the HTML table
// 2. Convert the rows to CSV format
// 3. Trigger a file download
// =============================================================
function exportCSV() {
// Optional: Students to implement this function 
  if (latestSummaryRows.length === 0) return;

  const records = ["Order ID,Order Date,Customer Name,Gender,Product Name,Category,Qty,Unit Price,Total Amount,Status"];

  for (const row of latestSummaryRows) {
    const gender = Object.hasOwn(genderLabels, row.gender) ? genderLabels[row.gender] : row.gender;
    const status = getOrderStatus(row.status)?.label ?? row.status;
    const date = row.orderDate?.split(".")[0].replace("T", " ");
    const fields = [
      escapeCSVField(row.orderId),
      escapeCSVField(date, true),
      escapeCSVField(row.customerName, true),
      escapeCSVField(gender, true),
      escapeCSVField(row.productName, true),
      escapeCSVField(row.productCategory, true),
      escapeCSVField(row.quantity),
      formatCSVAmount(row.unitPrice),
      formatCSVAmount(row.totalAmount),
      escapeCSVField(status, true),
    ];
    records.push(fields.join(","));
  }

  downloadCSV(records.join("\r\n") + "\r\n");
}

function formatCSVAmount(value) {
  return Number.isFinite(value) ? value.toFixed(2) : "";
}

function downloadCSV(csv) {
  const blob = new Blob(["\uFEFF", csv], {
    type: "text/csv;charset=utf-8",
  });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  const date = new Date().toLocaleDateString("sv-SE", { timeZone: "Asia/Singapore" });
  link.href = url;
  link.download = `sales_order_summary_${date}.csv`;
  document.body.appendChild(link);
  try {
    link.click();
  } finally {
    link.remove();
    setTimeout(() => URL.revokeObjectURL(url), 0);
  }
}

function escapeCSVField(value, protectText = false) {
  if (value == null) return "";
  let field = String(value);
  if (protectText && /^\s*[=+@\-\t\r\n]/.test(field)) {
    field = "'" + field;
  }
  return /[",\r\n]/.test(field) ? '"' + field.replace(/"/g, '""') + '"' : field;
}
