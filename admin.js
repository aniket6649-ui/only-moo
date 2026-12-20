/* only.moo admin dashboard — no design changes to the public website. */
(function () {
  "use strict";

  const loginView = document.getElementById("loginView");
  const dashboardView = document.getElementById("dashboardView");
  const loginForm = document.getElementById("loginForm");
  const loginStatus = document.getElementById("loginStatus");
  const dashboardStatus = document.getElementById("dashboardStatus");
  const filterForm = document.getElementById("filterForm");
  const clearFiltersBtn = document.getElementById("clearFiltersBtn");
  const logoutBtn = document.getElementById("logoutBtn");
  const searchInput = document.getElementById("filterSearch");
  const serviceInput = document.getElementById("filterService");
  const fromInput = document.getElementById("filterFrom");
  const toInput = document.getElementById("filterTo");
  const resultCount = document.getElementById("resultCount");
  const rows = document.getElementById("enquiryRows");

  const serviceNames = {
    "web-design": "Website Design",
    "web-development": "Website Development",
    "social-media-design": "Social Media Design",
    "branding-logo": "Branding and Logo Design",
    "digital-marketing": "Digital Marketing",
    "creative-design": "Creative Design",
    other: "Something else"
  };

  const statusLabels = {
    ok: "Done",
    mock: "Mock test",
    not_configured: "Not configured",
    failed: "Failed"
  };

  function setStatus(element, message, type) {
    element.textContent = message;
    element.classList.remove("is-success", "is-error");
    if (type) element.classList.add("is-" + type);
  }

  function showLogin(message, type) {
    dashboardView.hidden = true;
    loginView.hidden = false;
    setStatus(loginStatus, message || "", type || "");
  }

  function showDashboard(message, type) {
    loginView.hidden = true;
    dashboardView.hidden = false;
    dashboardStatus.textContent = "";
    if (message) setStatus(dashboardStatus, message, type);
  }

  async function api(url, options) {
    const opts = Object.assign({ credentials: "same-origin" }, options || {});
    const silent = opts.silent === true;
    delete opts.silent;
    const response = await fetch(url, opts);
    let data = null;
    try { data = await response.json(); } catch (error) { data = null; }
    if (response.status === 401) {
      const isLogin = url.indexOf("/api/admin/login") === 0;
      if (isLogin) {
        throw new Error(data && data.message ? data.message : "Incorrect email or password.");
      }
      if (!silent) {
        showLogin("Your session has ended. Please log in again.", "error");
        throw new Error("Unauthorized");
      }
      throw new Error("Not signed in");
    }
    if (!response.ok) {
      const message = data && data.message ? data.message : "Request failed. Please try again.";
      throw new Error(message);
    }
    return data;
  }

  function cell(text, className) {
    const td = document.createElement("td");
    td.textContent = text || "-";
    if (className) td.className = className;
    return td;
  }

  function formatDate(value) {
    const date = new Date(value);
    if (isNaN(date.getTime())) return value || "-";
    return date.toLocaleString();
  }

  function badge(value) {
    const span = document.createElement("span");
    span.className = "badge";
    if (/fail|error/i.test(value || "")) span.className += " is-failed";
    span.textContent = statusLabels[value] || value || "unknown";
    return span;
  }

  function render(items) {
    rows.textContent = "";

    if (!items.length) {
      const tr = document.createElement("tr");
      const td = document.createElement("td");
      td.colSpan = 8;
      td.className = "admin-empty";
      td.textContent = "No enquiries match these filters.";
      tr.appendChild(td);
      rows.appendChild(tr);
      return;
    }

    items.forEach(function (item) {
      const tr = document.createElement("tr");

      tr.appendChild(cell(formatDate(item.submittedAt)));
      tr.appendChild(cell(item.name));
      tr.appendChild(cell(item.email));
      tr.appendChild(cell(serviceNames[item.service] || item.service || "-"));
      tr.appendChild(cell(item.details, "details"));

      const sheetsTd = document.createElement("td");
      sheetsTd.appendChild(badge(item.sheetsStatus));
      tr.appendChild(sheetsTd);

      const emailTd = document.createElement("td");
      emailTd.appendChild(badge(item.emailStatus));
      tr.appendChild(emailTd);

      const actionTd = document.createElement("td");
      const del = document.createElement("button");
      del.type = "button";
      del.className = "admin-delete";
      del.textContent = "Delete";
      del.addEventListener("click", async function () {
        if (!window.confirm("Delete this enquiry permanently?")) return;
        del.disabled = true;
        try {
          await api("/api/admin/enquiries?id=" + encodeURIComponent(item.id), { method: "DELETE" });
          await loadEnquiries(false);
          setStatus(dashboardStatus, "Enquiry deleted.", "success");
        } catch (error) {
          setStatus(dashboardStatus, error.message, "error");
          del.disabled = false;
        }
      });
      actionTd.appendChild(del);
      tr.appendChild(actionTd);

      rows.appendChild(tr);
    });
  }

  async function loadEnquiries(showLoading) {
    if (showLoading) setStatus(dashboardStatus, "Loading enquiries...", "");
    const params = new URLSearchParams();
    if (searchInput.value.trim()) params.set("q", searchInput.value.trim());
    if (serviceInput.value) params.set("service", serviceInput.value);
    if (fromInput.value) params.set("from", fromInput.value);
    if (toInput.value) params.set("to", toInput.value);

    const data = await api("/api/admin/enquiries?" + params.toString());
    render(data.items || []);
    resultCount.textContent = "Showing " + (data.items || []).length + " of " + (data.total || 0) + " enquiries";
    setStatus(dashboardStatus, "", "");
  }

  loginForm.addEventListener("submit", async function (event) {
    event.preventDefault();
    const button = loginForm.querySelector("button");
    button.disabled = true;
    setStatus(loginStatus, "Signing in...", "");

    try {
      await api("/api/admin/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: document.getElementById("adminEmail").value.trim(),
          password: document.getElementById("adminPassword").value
        })
      });
      loginForm.reset();
      showDashboard();
      await loadEnquiries(true);
      setStatus(dashboardStatus, "Signed in.", "success");
    } catch (error) {
      setStatus(loginStatus, error.message, "error");
    } finally {
      button.disabled = false;
    }
  });

  filterForm.addEventListener("submit", async function (event) {
    event.preventDefault();
    try { await loadEnquiries(true); }
    catch (error) { setStatus(dashboardStatus, error.message, "error"); }
  });

  clearFiltersBtn.addEventListener("click", async function () {
    searchInput.value = "";
    serviceInput.value = "";
    fromInput.value = "";
    toInput.value = "";
    try { await loadEnquiries(true); }
    catch (error) { setStatus(dashboardStatus, error.message, "error"); }
  });

  logoutBtn.addEventListener("click", async function () {
    try {
      await api("/api/admin/logout", { method: "POST" });
      showLogin("Signed out.", "success");
    } catch (error) {
      setStatus(dashboardStatus, error.message, "error");
    }
  });

  api("/api/admin/session", { silent: true })
    .then(function () {
      showDashboard();
      return loadEnquiries(true);
    })
    .catch(function () {
      showLogin();
    });
})();
