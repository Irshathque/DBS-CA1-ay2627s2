document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }

  document.getElementById("navUsername").textContent = localStorage.getItem("username") || "User";
  document.getElementById("reviewForm").addEventListener("submit", submitReview);
  document.getElementById("productSelect").addEventListener("change", updatePlaceholderStyle);
  document.getElementById("ratingSelect").addEventListener("change", updatePlaceholderStyle);
  loadProducts();
});

async function loadProducts() {
  const token = localStorage.getItem("token");
  const productSelect = document.getElementById("productSelect");

  try {
    const res = await fetch("/api/product/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });

    if (res.status === 401 || res.status === 403) {
      logout();
      return;
    }

    const data = await res.json();
    if (!res.ok || !data.success || !Array.isArray(data.products)) {
      showMessage(data.message || "Failed to load products. Please try again.", "error");
      return;
    }

    // Keep the initial "Select a product" option for direct page visits.
    productSelect.length = 1;
    data.products.forEach((product) => {
      const option = document.createElement("option");
      option.value = product.id;
      option.textContent = product.name;
      productSelect.appendChild(option);
    });

    const selectedProductId = localStorage.getItem("selectedProductId");
    if (selectedProductId) {
      productSelect.value = selectedProductId;
      if (productSelect.value !== selectedProductId) {
        productSelect.value = "";
        showMessage("The selected product is unavailable. Please choose another product.", "error");
      }
    }
    updatePlaceholderStyle();
  } catch (err) {
    showMessage("Failed to load products. Please try again.", "error");
  }
}

async function submitReview(e) {
  e.preventDefault();

  const token = localStorage.getItem("token");
  if (!token) {
    logout();
    return;
  }

  const form = document.getElementById("reviewForm");
  const submitBtn = document.getElementById("submitReviewBtn");
  const productId = document.getElementById("productSelect").value || null;
  const ratingValue = document.getElementById("ratingSelect").value;
  const rating = ratingValue ? Number(ratingValue) : null;
  const reviewText = document.getElementById("reviewText").value;

  submitBtn.disabled = true;
  submitBtn.textContent = "Submitting...";

  try {
    const res = await fetch("/api/review/create", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ productId, rating, reviewText }),
    });

    if (res.status === 401 || res.status === 403) {
      logout();
      return;
    }

    const data = await res.json();
    if (res.ok && data.success) {
      showMessage("Review created successfully.", "success");
      form.reset();
      updatePlaceholderStyle();
      localStorage.removeItem("selectedProductId");
      localStorage.removeItem("selectedProductName");
    } else if (res.status >= 500) {
      showMessage("Server error. Please try again later.", "error");
    } else {
      showMessage(data.message || "Could not create review. Please try again.", "error");
    }
  } catch (err) {
    showMessage("Could not reach the server. Please try again.", "error");
  } finally {
    submitBtn.disabled = false;
    submitBtn.textContent = "Submit Review";
  }
}

function updatePlaceholderStyle() {
  ["productSelect", "ratingSelect"].forEach((id) => {
    const select = document.getElementById(id);
    select.classList.toggle("placeholder-selected", !select.value);
  });
}

function showMessage(message, type) {
  const el = document.getElementById("message");
  el.textContent = message;
  el.className = `message ${type}`;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
