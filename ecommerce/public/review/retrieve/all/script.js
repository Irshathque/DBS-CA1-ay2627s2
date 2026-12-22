document.addEventListener("DOMContentLoaded", async () => {
  if (!requireAuth()) return;
  if (!await loadComponents()) return;

  displayUsername();
  await loadReviews();
});

async function loadReviews() {
  const loadingState = document.getElementById("loadingState");
  const emptyState = document.getElementById("emptyState");
  const reviewList = document.getElementById("reviewList");

  loadingState.classList.remove("hidden");
  emptyState.classList.add("hidden");
  reviewList.replaceChildren();
  hideMessage();

  try {
    const response = await fetch("/api/review/retrieve/all", {
      headers: getAuthHeaders(),
    });

    if (handleAuthError(response)) return;

    const data = await response.json().catch(() => null);
    if (!response.ok || !data || data.success !== true || !Array.isArray(data.reviews)) {
      const message = response.status >= 500
        ? "Server error. Please try again later."
        : data?.message || "Could not load reviews. Please try again.";
      showMessage(message, "error");
      return;
    }

    if (data.reviews.length === 0) {
      emptyState.classList.remove("hidden");
      return;
    }

    // PostgreSQL has already ordered the reviews by update time and review ID.
    data.reviews.forEach((review) => reviewList.appendChild(createReviewCard(review)));
  } catch (err) {
    showMessage("Could not reach the server. Please try again.", "error");
  } finally {
    loadingState.classList.add("hidden");
  }
}

function formatReviewDate(value) {
  if (!value) return "Not available";

  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "Not available";

  return date.toLocaleString("en-SG", {
    day: "numeric",
    month: "short",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
}

function createReviewCard(review) {
  const card = document.createElement("article");
  card.className = "review-card";

  const header = document.createElement("div");
  header.className = "review-card-header";

  const productName = document.createElement("h2");
  productName.className = "review-product-name";
  productName.textContent = review.productName || "Product name unavailable";

  const rating = document.createElement("span");
  rating.className = "review-rating";
  rating.textContent = `${"★".repeat(review.rating)}${"☆".repeat(5 - review.rating)} ${review.rating}/5`;
  rating.setAttribute("aria-label", `Rating: ${review.rating} out of 5 stars`);

  header.append(productName, rating);

  const reviewText = document.createElement("p");
  reviewText.className = "review-text";
  reviewText.textContent = review.reviewText;

  const dates = document.createElement("div");
  dates.className = "review-dates";

  const createdAt = document.createElement("span");
  createdAt.textContent = `Created: ${formatReviewDate(review.createdAt)}`;

  const updatedAt = document.createElement("span");
  updatedAt.textContent = `Last updated: ${formatReviewDate(review.updatedAt)}`;
  dates.append(createdAt, updatedAt);

  const actions = document.createElement("div");
  actions.className = "review-card-actions";

  const updateLink = document.createElement("a");
  updateLink.className = "review-btn review-btn-update";
  updateLink.href = `/review/update?reviewId=${encodeURIComponent(review.reviewId)}`;
  updateLink.textContent = "Update";

  const deleteLink = document.createElement("a");
  deleteLink.className = "review-btn review-btn-delete";
  deleteLink.href = `/review/delete?reviewId=${encodeURIComponent(review.reviewId)}`;
  deleteLink.textContent = "Delete";

  actions.append(updateLink, deleteLink);
  card.append(header, reviewText, dates, actions);
  return card;
}
