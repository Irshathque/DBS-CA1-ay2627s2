// Basic instructions are provided to guide students.
// Students are required to implement any additional code deem necessary
// for their app to work.
let latestSummaryRows = [];
let summaryRequestId = 0;

document.addEventListener("DOMContentLoaded", async () => {
  // Redirect non-admins away
  if (!requireAuth(1)) return;
  if (!await loadComponents()) return;

  displayUsername("Admin");

  document.getElementById("startDate").value = "";
  document.getElementById("endDate").value = "";
  document.getElementById("productCategory").value = "";
  document.getElementById("genderFilter").value = "";
  document.getElementById("statusFilter").value = "";
  document.getElementById("sortBy").value = "order_date";
  await loadSummary();
});

function formatDate(date) {
  return date.toISOString().split("T")[0];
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
  hideMessage();
  table.setAttribute("aria-busy", "true");
  resultCount.textContent = "Loading sales order summary...";

  try {
    const response = await fetch(query ? `${endpoint}?${query}` : endpoint, {
      headers: getAuthHeaders(),
    });
    if (requestId !== summaryRequestId || handleAuthError(response)) return;

    const data = await response.json().catch(() => null);
    if (requestId !== summaryRequestId) return;
    if (!response.ok || data?.success !== true || !Array.isArray(data.rows) ||
        !data.summary || typeof data.summary !== "object" || Array.isArray(data.summary)) {
      const message = response.status === 400 && typeof data?.message === "string"
        ? data.message
        : "Could not load the sales order summary. Please try again.";
      showMessage(message, "error");
      return;
    }

    renderTable(data.rows);
    updateStatCards(data.summary);
    latestSummaryRows = data.rows;
  } catch (err) {
    if (requestId === summaryRequestId) {
      showMessage("Could not reach the server. Please try again.", "error");
    }
  } finally {
    if (requestId === summaryRequestId) {
      table.setAttribute("aria-busy", "false");
      if (resultCount.textContent === "Loading sales order summary...") {
        resultCount.textContent = "No data loaded";
      }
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
}

// =============================================================
// TODO: Implement this function to update the stat cards
// This function should:
// 1. Accept an array of rows as a parameter
// 2. Calculate the total orders, total revenue, total customers
//    and average order value 
// 3. Display the values in the stat cards
// =============================================================
function updateStatCards(rows) {
// TODO: Students to implement this function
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
  ["statTotalOrders", "statTotalRevenue", "statTotalCustomers", "statAvgOrder"]
    .forEach((id) => {
      document.getElementById(id).textContent = "–";
    });
}

function resetFilters() {
  const today = new Date();
  const sixMonthsAgo = new Date();
  sixMonthsAgo.setMonth(today.getMonth() - 6);

  document.getElementById("startDate").value = formatDate(sixMonthsAgo);
  document.getElementById("endDate").value = formatDate(today);
  document.getElementById("productCategory").value = "";
  document.getElementById("sortBy").value = "order_date";
  document.getElementById("genderFilter").value = "";
  document.getElementById("statusFilter").value = "";

  clearTable();
  hideMessage();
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
}
