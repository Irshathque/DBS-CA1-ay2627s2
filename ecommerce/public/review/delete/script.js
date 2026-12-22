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

  document.getElementById("deleteReviewBtn").addEventListener("click", () => {
    deleteReview(reviewId);
  });
});

async function loadReview(reviewId) {
  const loadingState = document.getElementById("loadingState");
  const details = document.getElementById("reviewDetails");

  loadingState.classList.remove("hidden");
  details.classList.add("hidden");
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

    document.getElementById("productName").textContent = review.productName;
    document.getElementById("reviewRating").textContent = `${review.rating} out of 5 stars`;
    document.getElementById("reviewText").textContent = review.reviewText;
    details.classList.remove("hidden");
    return true;
  } catch (err) {
    showMessage("Could not reach the server. Please try again.", "error");
    return false;
  } finally {
    loadingState.classList.add("hidden");
  }
}

async function deleteReview(reviewId) {
  const deleteBtn = document.getElementById("deleteReviewBtn");
  if (deleteBtn.disabled) return;

  if (!getAuthToken()) {
    logout();
    return;
  }

  deleteBtn.disabled = true;
  deleteBtn.textContent = "Deleting...";
  hideMessage();
  let deleted = false;

  try {
    const response = await fetch(`/api/review/delete/${encodeURIComponent(reviewId)}`, {
      method: "DELETE",
      headers: getAuthHeaders(),
    });

    if (handleAuthError(response)) return;

    const data = await response.json().catch(() => null);
    if (response.ok && data?.success === true && data.reviewId === reviewId) {
      deleted = true;
      document.getElementById("reviewDetails").classList.add("hidden");
      showMessage("Review deleted successfully.", "success");

      // Keep the existing Cancel link as the way back after a successful deletion.
      const actions = document.querySelector(".form-actions");
      const backLink = document.getElementById("cancelReviewBtn");
      deleteBtn.remove();
      backLink.textContent = "Back to My Reviews";
      document.getElementById("reviewDetails").after(actions);
    } else if (response.status >= 500) {
      showMessage("Server error. Please try again later.", "error");
    } else {
      showMessage(data?.message || "Could not delete your review. Please try again.", "error");
    }
  } catch (err) {
    showMessage("Could not reach the server. Please try again.", "error");
  } finally {
    if (!deleted) {
      deleteBtn.disabled = false;
      deleteBtn.textContent = "Delete Review";
    }
  }
}
