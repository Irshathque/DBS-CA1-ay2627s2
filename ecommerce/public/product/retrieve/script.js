let allProducts = [];
let selectedProductId = null;
let reviewRequestId = 0;

document.addEventListener("DOMContentLoaded", async () => {
  if (!requireAuth()) return;
  if (!await loadComponents()) return;

  displayUsername();
  document.getElementById("backToProductsBtn").addEventListener("click", backToProducts);
  document.getElementById("selectedWriteReviewBtn").addEventListener("click", (event) => {
    event.preventDefault();
    const product = allProducts.find((item) => item.id === selectedProductId);
    if (product) goToReview(product.id, product.name);
  });
  window.addEventListener("popstate", showProductFromUrl);
  loadProducts();
});

// =============================================================
// TODO: Implement this function to create a comment
// This function should:
// 1. Read the review ID and comment text from the form
// 2. Send a POST request to /api/comment/create
// 3. Display a success or error message
// =============================================================
async function createComment(event, reviewId, parentCommentId) {
  // TODO: Students to implement this function

  event.preventDefault();
  const form = event.currentTarget;
  const submit = form.querySelector('button[type="submit"]');
  if (submit.disabled) return;

  const discussion = form.closest(".discussion-comments");
  const commentText = form.querySelector("textarea").value;
  const requestId = reviewRequestId;
  const buttonText = submit.textContent;
  submit.disabled = true;
  submit.textContent = "Submitting...";
  hideMessage();

  try {
    const response = await fetch("/api/comment/create", {
      method: "POST",
      headers: { ...getAuthHeaders(), "Content-Type": "application/json" },
      body: JSON.stringify({ reviewId, commentText, parentCommentId }),
    });
    if (requestId !== reviewRequestId || !discussion.isConnected) return;
    if (handleAuthError(response)) return;

    const data = await response.json().catch(() => null);
    if (requestId !== reviewRequestId || !discussion.isConnected) return;
    if (!response.ok || data?.success !== true) {
      showMessage(response.status >= 500
        ? "Server error. Please try again later."
        : data?.message || "Could not post your comment. Please try again.", "error");
      return;
    }

    form.reset();
    showMessage(parentCommentId === null ? "Comment posted successfully." : "Reply posted successfully.", "success");
    loadComments(reviewId, discussion, requestId);
  } catch (err) {
    if (requestId === reviewRequestId && discussion.isConnected) {
      showMessage("Could not reach the server. Please try again.", "error");
    }
  } finally {
    submit.disabled = false;
    submit.textContent = buttonText;
  }
}

// =============================================================
// TODO: Implement this function to delete a comment
// This function should:
// 1. Read the comment ID from the form
// 2. Send a DELETE request to /api/comment/delete
// 3. Display a success or error message
// =============================================================
async function deleteComment(commentId, reviewId, button) {
  // TODO: Students to implement this function
  if (button.disabled || !window.confirm("Delete this comment? Its text will be removed, but existing replies will remain visible.")) {
    return;
  }

  const discussion = button.closest(".discussion-comments");
  const requestId = reviewRequestId;
  button.disabled = true;
  button.textContent = "Deleting...";
  hideMessage();

  try {
    const response = await fetch(`/api/comment/delete/${encodeURIComponent(commentId)}`, {
      method: "DELETE",
      headers: getAuthHeaders(),
    });
    if (requestId !== reviewRequestId || !discussion.isConnected) return;
    if (handleAuthError(response)) return;

    const data = await response.json().catch(() => null);
    if (requestId !== reviewRequestId || !discussion.isConnected) return;
    if (!response.ok || data?.success !== true) {
      showMessage(response.status >= 500
        ? "Server error. Please try again later."
        : data?.message || "Could not delete your comment. Please try again.", "error");
      return;
    }

    showMessage("Comment deleted successfully.", "success");
    loadComments(reviewId, discussion, requestId);
  } catch (err) {
    if (requestId === reviewRequestId && discussion.isConnected) {
      showMessage("Could not reach the server. Please try again.", "error");
    }
  } finally {
    button.disabled = false;
    button.textContent = "Delete";
  }
}

async function loadProducts() {
  try {
    const res = await fetch("/api/product/retrieve/all", {
      headers: getAuthHeaders(),
    });
    if (handleAuthError(res)) return;

    const data = await res.json().catch(() => null);
    if (res.ok && data?.success === true && Array.isArray(data.products)) {
      allProducts = data.products;
      renderProducts(allProducts);
      showProductFromUrl();
    } else {
      showMessage(data?.message || "Failed to load products. Please try again.", "error");
    }
  } catch (err) {
    showMessage("Failed to load products. Please try again.", "error");
  }
}

function textElement(tag, className, value) {
  const element = document.createElement(tag);
  element.className = className;
  element.textContent = value;
  return element;
}

function renderProducts(products) {
  const grid = document.getElementById("productGrid");
  const countEl = document.getElementById("productCount");

  countEl.textContent = `Showing ${products.length} product${products.length !== 1 ? "s" : ""}`;
  grid.replaceChildren();

  if (products.length === 0) {
    const noResults = document.createElement("div");
    noResults.className = "no-results";
    const icon = textElement("div", "no-results-icon", "🔍");
    const heading = textElement("h3", "", "No products found");
    const message = textElement("p", "", "Try adjusting your search or filter.");
    noResults.append(icon, heading, message);
    grid.appendChild(noResults);
    return;
  }

  products.forEach((p) => {
    const stockClass = p.stockQuantity === 0 ? "out" : p.stockQuantity < 20 ? "low" : "";
    const stockLabel = p.stockQuantity === 0 ? "Out of Stock" : `${p.stockQuantity} in stock`;
    const card = document.createElement("div");
    card.className = "product-card";
    const image = document.createElement("div");
    image.className = "product-image-wrapper";
    const placeholder = textElement("div", "product-image-placeholder", "🍶");
    const badge = textElement("span", "product-type-badge", p.productType || "Bottle");
    image.append(placeholder, badge);

    const body = document.createElement("div");
    body.className = "product-body";
    const name = textElement("div", "product-name", p.name);
    const description = textElement("div", "product-description", p.description || "No description available.");
    const country = textElement("div", "product-country", `🌏 Made in ${p.country || "N/A"}`);
    const meta = document.createElement("div");
    meta.className = "product-meta";
    const price = textElement("span", "product-price", `S$${parseFloat(p.unitPrice).toFixed(2)}`);
    const stock = textElement("span", `product-stock ${stockClass}`, stockLabel);
    meta.append(price, stock);

    const writeButton = document.createElement("button");
    writeButton.type = "button";
    writeButton.className = "btn-review";
    writeButton.textContent = "✍️ Write a Review";
    writeButton.addEventListener("click", () => goToReview(p.id, p.name));
    const viewButton = document.createElement("button");
    viewButton.type = "button";
    viewButton.className = "btn-review";
    viewButton.textContent = "View Reviews";
    viewButton.addEventListener("click", () => openProduct(p.id));
    body.append(name, description, country, meta, writeButton, viewButton);
    card.append(image, body);
    grid.appendChild(card);
  });
}

function openProduct(productId) {
  window.history.pushState({}, "", `/product/retrieve/?productId=${encodeURIComponent(productId)}`);
  showProductFromUrl();
}

function backToProducts() {
  window.history.pushState({}, "", "/product/retrieve/");
  showProductFromUrl();
}

function showProductFromUrl() {
  // A new number invalidates old responses, even after leaving and returning
  // to the same product.
  reviewRequestId += 1;

  const listing = document.getElementById("productListing");
  const selected = document.getElementById("selectedProductSection");
  const productIdValue = new URLSearchParams(window.location.search).get("productId");
  const productId = Number(productIdValue);
  selectedProductId = null;
  hideMessage();
  selected.classList.add("hidden");
  listing.classList.remove("hidden");

  if (productIdValue === null) return;
  if (!/^\d+$/.test(productIdValue) || !Number.isSafeInteger(productId) || productId < 1) {
    showMessage("Invalid product link. Please select a product from the list.", "error");
    return;
  }

  const product = allProducts.find((item) => item.id === productId);
  if (!product) {
    showMessage("This product is unavailable. Please select another product.", "error");
    return;
  }

  selectedProductId = productId;
  renderSelectedProduct(product);
  listing.classList.add("hidden");
  selected.classList.remove("hidden");
  loadProductReviews(productId, reviewRequestId);
}

function renderSelectedProduct(product) {
  const details = document.getElementById("selectedProductDetails");
  details.replaceChildren();
  document.getElementById("selectedProductTitle").textContent = product.name;

  const imageBox = document.createElement("div");
  imageBox.className = "selected-product-image";
  if (product.imageUrl) {
    const image = document.createElement("img");
    image.src = product.imageUrl;
    image.alt = product.name;
    image.addEventListener("error", () => {
      imageBox.textContent = "🍶";
    }, { once: true });
    imageBox.appendChild(image);
  } else {
    imageBox.textContent = "🍶";
  }

  const info = document.createElement("div");
  info.className = "selected-product-info";
  const description = document.createElement("p");
  description.className = "selected-product-description";
  description.textContent = product.description || "No description available.";

  const meta = document.createElement("div");
  meta.className = "selected-product-meta";
  const price = document.createElement("span");
  price.className = "selected-product-price";
  price.textContent = `S$${parseFloat(product.unitPrice).toFixed(2)}`;
  const stock = document.createElement("span");
  stock.textContent = product.stockQuantity === 0 ? "Out of Stock" : `${product.stockQuantity} in stock`;
  const country = document.createElement("span");
  country.textContent = `Made in ${product.country || "N/A"}`;
  const type = document.createElement("span");
  type.textContent = product.productType || "Bottle";
  meta.append(price, stock, country, type);
  info.append(description, meta);
  details.append(imageBox, info);
}

async function loadProductReviews(productId, requestId) {
  const loading = document.getElementById("reviewsLoadingState");
  const empty = document.getElementById("reviewsEmptyState");
  const error = document.getElementById("reviewsErrorState");
  const list = document.getElementById("productReviewList");
  loading.classList.remove("hidden");
  empty.classList.add("hidden");
  error.classList.add("hidden");
  list.replaceChildren();

  try {
    const response = await fetch(`/api/review/retrieve/product/${encodeURIComponent(productId)}`, {
      headers: getAuthHeaders(),
    });
    if (requestId !== reviewRequestId) return;
    if (handleAuthError(response)) return;

    const data = await response.json().catch(() => null);
    if (requestId !== reviewRequestId) return;
    if (!response.ok || data?.success !== true || !Array.isArray(data.reviews)) {
      error.textContent = response.status >= 500
        ? "Server error. Please try again later."
        : data?.message || "Reviews could not be loaded. Please try again.";
      error.classList.remove("hidden");
      return;
    }

    if (data.reviews.length === 0) {
      empty.classList.remove("hidden");
      return;
    }

    // PostgreSQL already ordered these reviews; render them in that order.
    data.reviews.forEach((review) => {
      const card = createProductReviewCard(review);
      list.appendChild(card);
      loadComments(review.reviewId, card.querySelector(".discussion-comments"), requestId);
    });
  } catch (err) {
    if (requestId === reviewRequestId) {
      error.textContent = "Could not reach the server. Please try again.";
      error.classList.remove("hidden");
    }
  } finally {
    if (requestId === reviewRequestId) loading.classList.add("hidden");
  }
}

function formatProductReviewDate(value) {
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

function createProductReviewCard(review) {
  const card = document.createElement("article");
  card.className = "discussion-review-card";

  const header = document.createElement("div");
  header.className = "discussion-review-header";
  const reviewer = document.createElement("h4");
  reviewer.className = "discussion-reviewer";
  reviewer.textContent = review.username;
  const rating = document.createElement("span");
  rating.className = "discussion-review-rating";
  rating.textContent = `${"★".repeat(review.rating)}${"☆".repeat(5 - review.rating)} ${review.rating}/5`;
  rating.setAttribute("aria-label", `Rating: ${review.rating} out of 5 stars`);
  header.append(reviewer, rating);

  const text = document.createElement("p");
  text.className = "discussion-review-text";
  text.textContent = review.reviewText;
  const dates = document.createElement("div");
  dates.className = "discussion-review-date";
  const created = document.createElement("span");
  created.textContent = `Created: ${formatProductReviewDate(review.createdAt)}`;
  const updated = document.createElement("span");
  updated.textContent = `Last updated: ${formatProductReviewDate(review.updatedAt)}`;
  dates.append(created, updated);

  const discussion = document.createElement("section");
  discussion.className = "discussion-comments";
  discussion.dataset.reviewId = review.reviewId;
  const discussionTitle = document.createElement("h5");
  discussionTitle.textContent = "Comments";
  const commentList = document.createElement("div");
  commentList.className = "comment-list";
  const loading = document.createElement("p");
  loading.className = "comments-state";
  loading.textContent = "Loading comments...";
  const empty = document.createElement("p");
  empty.className = "comments-state hidden";
  empty.textContent = "No comments yet.";
  const error = document.createElement("p");
  error.className = "comments-state error hidden";
  error.textContent = "Comments could not be loaded. Please try again.";
  discussion.append(discussionTitle, loading, empty, error, commentList);

  if (review.canComment === true) {
    discussion.appendChild(createCommentForm(review.reviewId, null));
  }

  card.append(header, text, dates, discussion);
  return card;
}

function createCommentForm(reviewId, parentCommentId) {
  const isReply = parentCommentId !== null;
  const form = document.createElement("form");
  form.className = isReply ? "comment-form hidden" : "comment-form";
  const label = document.createElement("label");
  const inputId = isReply ? `replyText-${parentCommentId}` : `commentText-${reviewId}`;
  label.htmlFor = inputId;
  label.textContent = isReply ? "Write a reply" : "Add a comment";
  const textarea = document.createElement("textarea");
  textarea.id = inputId;
  textarea.placeholder = isReply ? "Write a reply..." : "Write a comment...";
  const actions = document.createElement("div");
  actions.className = "comment-form-actions";
  const submit = document.createElement("button");
  submit.type = "submit";
  submit.className = "discussion-btn discussion-btn-submit";
  submit.textContent = isReply ? "Submit Reply" : "Submit Comment";
  const cancel = document.createElement("button");
  cancel.type = "button";
  cancel.className = "discussion-btn discussion-btn-cancel";
  cancel.textContent = "Cancel";
  cancel.addEventListener("click", () => {
    if (submit.disabled) return;
    form.reset();
    if (isReply) form.classList.add("hidden");
  });
  actions.append(submit, cancel);
  form.append(label, textarea, actions);
  form.addEventListener("submit", (event) => createComment(event, reviewId, parentCommentId));
  return form;
}

async function loadComments(reviewId, discussion, requestId) {
  const loadId = String(Number(discussion.dataset.loadId || 0) + 1);
  discussion.dataset.loadId = loadId;
  const [loading, empty, error] = discussion.querySelectorAll(".comments-state");
  const list = discussion.querySelector(".comment-list");
  loading.classList.remove("hidden");
  empty.classList.add("hidden");
  error.classList.add("hidden");
  list.replaceChildren();
  try {
    const response = await fetch(`/api/comment/retrieve/${encodeURIComponent(reviewId)}`, {
      headers: getAuthHeaders(),
    });
    if (requestId !== reviewRequestId || discussion.dataset.loadId !== loadId) return;
    if (handleAuthError(response)) return;

    const data = await response.json().catch(() => null);
    if (requestId !== reviewRequestId || discussion.dataset.loadId !== loadId) return;
    if (!response.ok || data?.success !== true || !Array.isArray(data.comments)) {
      error.textContent = response.status >= 500
        ? "Server error. Please try again later."
        : data?.message || "Comments could not be loaded. Please try again.";
      error.classList.remove("hidden");
      return;
    }

    if (data.comments.length === 0) {
      empty.classList.remove("hidden");
      return;
    }

    renderComments(data.comments, list, reviewId);
  } catch (err) {
    if (requestId === reviewRequestId && discussion.dataset.loadId === loadId) {
      error.textContent = "Could not reach the server. Please try again.";
      error.classList.remove("hidden");
    }
  } finally {
    if (requestId === reviewRequestId && discussion.dataset.loadId === loadId) loading.classList.add("hidden");
  }
}

function renderComments(comments, list, reviewId) {
  const nodes = new Map();

  // Build all nodes first, so a reply can be linked even if its parent appears later.
  comments.forEach((comment) => {
    const item = document.createElement("article");
    item.className = "comment-item";
    if (!comment.isDeleted) {
      const header = document.createElement("div");
      header.className = "comment-header";
      const author = document.createElement("strong");
      author.className = "comment-author";
      author.textContent = comment.username;
      const date = document.createElement("span");
      date.className = "comment-date";
      date.textContent = formatProductReviewDate(comment.createdAt);
      header.append(author, date);
      item.appendChild(header);
    }

    const text = document.createElement("p");
    text.className = comment.isDeleted ? "comment-deleted" : "comment-text";
    text.textContent = comment.isDeleted
      ? "This comment was deleted by its author."
      : comment.commentText;
    item.appendChild(text);

    if (!comment.isDeleted && (comment.canReply === true || comment.canDelete === true)) {
      const actions = document.createElement("div");
      actions.className = "comment-actions";
      if (comment.canReply === true) {
        const reply = document.createElement("button");
        reply.type = "button";
        reply.className = "discussion-btn discussion-btn-reply";
        reply.textContent = "Reply";
        reply.addEventListener("click", () => {
          const form = item.querySelector(".comment-form");
          form.classList.remove("hidden");
          form.querySelector("textarea").focus();
        });
        actions.appendChild(reply);
      }
      if (comment.canDelete === true) {
        const remove = document.createElement("button");
        remove.type = "button";
        remove.className = "discussion-btn discussion-btn-delete";
        remove.textContent = "Delete";
        remove.addEventListener("click", () => deleteComment(comment.commentId, reviewId, remove));
        actions.appendChild(remove);
      }
      item.appendChild(actions);
    }

    if (!comment.isDeleted && comment.canReply === true) {
      item.appendChild(createCommentForm(reviewId, comment.commentId));
    }

    const children = document.createElement("div");
    children.className = "comment-children";
    item.appendChild(children);
    nodes.set(comment.commentId, { item, children });
  });

  // Iteration order from PostgreSQL also determines sibling order.
  comments.forEach((comment) => {
    const node = nodes.get(comment.commentId);
    const parent = nodes.get(comment.parentCommentId);
    if (parent && parent !== node) parent.children.appendChild(node.item);
    else list.appendChild(node.item);
  });
}

function filterProducts() {
  const search = document.getElementById("searchInput").value.toLowerCase();
  const category = document.getElementById("categoryFilter").value;
  const sort = document.getElementById("sortFilter").value;

  let filtered = allProducts.filter((p) => {
    const matchSearch =
      p.name.toLowerCase().includes(search) ||
      (p.description && p.description.toLowerCase().includes(search));
    const matchCategory = !category || p.productType === category;
    return matchSearch && matchCategory;
  });

  if (sort === "price-asc") filtered.sort((a, b) => a.unitPrice - b.unitPrice);
  else if (sort === "price-desc") filtered.sort((a, b) => b.unitPrice - a.unitPrice);
  else if (sort === "name-asc") filtered.sort((a, b) => a.name.localeCompare(b.name));

  renderProducts(filtered);
}

function goToReview(productId, productName) {
  localStorage.setItem("selectedProductId", productId);
  localStorage.setItem("selectedProductName", productName);
  window.location.href = "/review/create";
}
