function showMessage(message, type) {
  const el = document.getElementById("message");
  el.textContent = message;
  el.className = `message ${type}`;
}

function hideMessage() {
  document.getElementById("message").className = "message hidden";
}
