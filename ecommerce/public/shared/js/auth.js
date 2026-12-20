// These helpers manage the browser session; the server still verifies JWTs and roles.
function getAuthToken() {
  return localStorage.getItem("token");
}

function requireAuth(requiredRole) {
  if (!getAuthToken() || (requiredRole === 1 && parseInt(localStorage.getItem("role")) !== 1)) {
    window.location.href = "/auth/login";
    return false;
  }
  return true;
}

function displayUsername(defaultName = "User") {
  document.getElementById("navUsername").textContent = localStorage.getItem("username") || defaultName;
}

function getAuthHeaders() {
  return { Authorization: `Bearer ${getAuthToken()}` };
}

function handleAuthError(response) {
  if (response.status === 401 || response.status === 403) {
    logout();
    return true;
  }
  return false;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
