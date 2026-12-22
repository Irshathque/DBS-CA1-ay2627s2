document.addEventListener("DOMContentLoaded", async () => {
  if (!requireAuth()) return;

  const loadingState = document.getElementById("loadingState");
  if (!await loadComponents()) {
    loadingState.classList.add("hidden");
    showMessage("This page could not load completely. Please refresh.", "error");
    return;
  }

  displayUsername();

  const reviewIdValue = new URLSearchParams(window.location.search).get("reviewId");
  const reviewId = Number(reviewIdValue);
  if (!reviewIdValue || !/^\d+$/.test(reviewIdValue) ||
      !Number.isSafeInteger(reviewId) || reviewId < 1) {
    loadingState.classList.add("hidden");
    showMessage("Invalid review link. Please return to My Reviews and try again.", "error");
    return;
  }

  if (!await loadReview(reviewId)) return;

  document.getElementById("reviewForm").addEventListener("submit", (event) => {
    updateReview(event, reviewId);
  });
  document.getElementById("ratingSelect").addEventListener("change", updatePlaceholderStyle);
});

async function loadReview(reviewId) {
  const loadingState = document.getElementById("loadingState");
  const form = document.getElementById("reviewForm");

  loadingState.classList.remove("hidden");
  form.classList.add("hidden");
  hideMessage();

  try {
    const response = await fetch("/api/review/retrieve/all", {
      headers: getAuthHeaders(),
    });

    if (handleAuthError(response)) return false;

    const data = await response.json().catch(() => null);
    if (!response.ok || !data || data.success !== true || !Array.isArray(data.reviews)) {
      const message = response.status >= 500
        ? "Server error. Please try again later."
        : data?.message || "Could not load your review. Please try again.";
      showMessage(message, "error");
      return false;
    }

    // The retrieval API returns only reviews belonging to the authenticated member.
    const review = data.reviews.find((item) => item.reviewId === reviewId);
    if (!review) {
      showMessage("This review is unavailable. Please return to My Reviews.", "error");
      return false;
    }

    document.getElementById("productName").value = review.productName;
    document.getElementById("ratingSelect").value = String(review.rating);
    document.getElementById("reviewText").value = review.reviewText;
    updatePlaceholderStyle();
    form.classList.remove("hidden");
    return true;
  } catch (err) {
    showMessage("Could not reach the server. Please try again.", "error");
    return false;
  } finally {
    loadingState.classList.add("hidden");
  }
}

async function updateReview(event, reviewId) {
  event.preventDefault();

  const submitBtn = document.getElementById("updateReviewBtn");
  if (submitBtn.disabled) return;

  if (!getAuthToken()) {
    logout();
    return;
  }

  const ratingValue = document.getElementById("ratingSelect").value;
  const rating = ratingValue ? Number(ratingValue) : null;
  const reviewText = document.getElementById("reviewText").value;

  submitBtn.disabled = true;
  submitBtn.textContent = "Updating...";
  hideMessage();

  try {
    const response = await fetch(`/api/review/update/${encodeURIComponent(reviewId)}`, {
      method: "PUT",
      headers: {
        ...getAuthHeaders(),
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ rating, reviewText }),
    });

    if (handleAuthError(response)) return;

    const data = await response.json().catch(() => null);
    if (response.ok && data?.success === true && data.reviewId === reviewId) {
      showMessage("Review updated successfully.", "success");
    } else if (response.status >= 500) {
      showMessage("Server error. Please try again later.", "error");
    } else {
      showMessage(data?.message || "Could not update your review. Please try again.", "error");
    }
  } catch (err) {
    showMessage("Could not reach the server. Please try again.", "error");
  } finally {
    submitBtn.disabled = false;
    submitBtn.textContent = "Update Review";
  }
}

function updatePlaceholderStyle() {
  const ratingSelect = document.getElementById("ratingSelect");
  ratingSelect.classList.toggle("placeholder-selected", !ratingSelect.value);
}
