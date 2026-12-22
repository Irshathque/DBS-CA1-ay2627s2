const componentPaths = {
  "customer-navbar": "/shared/components/customer-navbar.html",
  "admin-navbar": "/shared/components/admin-navbar.html",
  "footer": "/shared/components/footer.html",
};

let componentsPromise;

function loadComponents() {
  if (componentsPromise) return componentsPromise;

  const placeholders = document.querySelectorAll("[data-component]");
  componentsPromise = Promise.all(Array.from(placeholders).map(async (placeholder) => {
    try {
      const response = await fetch(componentPaths[placeholder.dataset.component]);
      if (!response.ok) throw new Error(`HTTP ${response.status}`);

      const template = document.createElement("template");
      template.innerHTML = await response.text();
      const component = template.content.firstElementChild;
      if (!component) throw new Error("Empty component");

      // The product page already lists the current product section.
      if (placeholder.dataset.hideLink) {
        const link = component.querySelector(`a[href="${placeholder.dataset.hideLink}"]`);
        if (link) link.remove();
      }

      if (placeholder.dataset.component === "footer") {
        const suffix = component.querySelector(".admin-suffix");
        if (placeholder.dataset.adminFooter === "true") {
          const text = component.querySelector("p").textContent;
          component.querySelector("p").textContent = text;
        } else {
          suffix.remove();
        }
      }

      placeholder.replaceWith(component);
      return true;
    } catch (err) {
      console.error("Failed to load component:", placeholder.dataset.component, err);
      placeholder.textContent = "This page could not load completely. Please refresh.";
      return false;
    }
  })).then((results) => results.every(Boolean));

  return componentsPromise;
}

