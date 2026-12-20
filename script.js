/* =========================================================
   only.moo — Vanilla JavaScript
   Small, focused enhancements:
   1. Header background on scroll
   2. Mobile menu (including outside-click close)
   3. Service preselection from enquiry buttons
   4. Smooth scrolling with sticky-header offset
   5. Active navigation link
   6. Contact form validation and submission to server.ps1 (/api/contact)
   7. WhatsApp click-to-chat, scroll reveal, reduced-motion support, footer year
   ========================================================= */

// Lets CSS animate elements only when JavaScript is available.
document.body.classList.add("js-enabled");

const reduceMotion = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

const header = document.querySelector(".site-header");
const navToggle = document.getElementById("navToggle");
const primaryNav = document.getElementById("primaryNav");
const sections = document.querySelectorAll("main section[id]");
const navLinks = document.querySelectorAll(".primary-nav .nav-link");
const contactForm = document.getElementById("contactForm");
const formStatus = document.getElementById("formStatus");
const serviceSelect = document.getElementById("service");

/* ---------- 1. Header state on scroll ---------- */
function updateHeader() {
  header.classList.toggle("is-scrolled", window.scrollY > 20);
}

updateHeader();
window.addEventListener("scroll", updateHeader, { passive: true });

/* ---------- 2. Mobile menu ---------- */
function closeMenu() {
  primaryNav.classList.remove("is-open");
  navToggle.classList.remove("is-open");
  navToggle.setAttribute("aria-expanded", "false");
  navToggle.setAttribute("aria-label", "Open menu");
}

navToggle.addEventListener("click", function () {
  const isOpen = primaryNav.classList.toggle("is-open");
  navToggle.classList.toggle("is-open", isOpen);
  navToggle.setAttribute("aria-expanded", String(isOpen));
  navToggle.setAttribute("aria-label", isOpen ? "Close menu" : "Open menu");
});

primaryNav.querySelectorAll("a").forEach(function (link) {
  link.addEventListener("click", closeMenu);
});

// Clicking anywhere outside the open menu also closes it.
document.addEventListener("click", function (event) {
  if (!primaryNav.classList.contains("is-open")) return;
  if (primaryNav.contains(event.target) || navToggle.contains(event.target)) return;
  closeMenu();
});

// Escape key closes the menu and the project dialog too.
document.addEventListener("keydown", function (event) {
  if (event.key === "Escape") {
    closeMenu();
    closeProject();
  }
});

/* ---------- 3. Preselect a service from card enquiry buttons ---------- */
document.querySelectorAll("[data-service]").forEach(function (button) {
  button.addEventListener("click", function () {
    const value = button.getAttribute("data-service");
    const exists = Array.from(serviceSelect.options).some(function (option) {
      return option.value === value;
    });

    if (exists) serviceSelect.value = value;
  });
});

/* ---------- 3b. Concept project gallery dialog ----------
   The View Project buttons open a detail panel. The projects are
   clearly labelled as concept work, not completed client projects. */
const projects = {
  noir: {
    title: "Noir & Co.",
    category: "Brand Identity · Concept Project",
    description: "A refined identity direction built on quiet typography and gold foil detail. This is a realistic demo concept created to show our design style — not work completed for a client.",
    image: "assets/work-noir-brand.svg",
    alt: "Concept mockup of matte black business cards with a gold foil emblem"
  },
  aster: {
    title: "Aster Studio",
    category: "Web Design · Concept Project",
    description: "A calm, considered storefront experience explored across laptop and phone layouts. This is a realistic demo concept created to show our design style — not work completed for a client.",
    image: "assets/work-aster-web.svg",
    alt: "Concept mockup of a dark luxury storefront website on a laptop and phone"
  },
  solstice: {
    title: "Solstice",
    category: "Campaign Design · Concept Project",
    description: "A launch campaign direction explored through posters and print details with a gold sunburst motif. This is a realistic demo concept created to show our design style — not work completed for a client.",
    image: "assets/work-solstice-campaign.svg",
    alt: "Concept mockup of black campaign posters with gold sunburst artwork"
  }
};

const projectModal = document.getElementById("projectModal");
const modalImage = document.getElementById("modalImage");
const modalCategory = document.getElementById("modalCategory");
const modalTitle = document.getElementById("modalTitle");
const modalDescription = document.getElementById("modalDescription");
const modalCta = document.getElementById("modalCta");
const modalClose = projectModal.querySelector(".project-modal__close");
let lastFocusedElement = null;

function openProject(key) {
  const project = projects[key];
  if (!project) return;

  lastFocusedElement = document.activeElement;
  modalImage.src = project.image;
  modalImage.alt = project.alt;
  modalCategory.textContent = project.category;
  modalTitle.textContent = project.title;
  modalDescription.textContent = project.description;

  projectModal.hidden = false;
  document.body.classList.add("modal-open");
  modalClose.focus();
}

function closeProject() {
  if (projectModal.hidden) return;

  projectModal.hidden = true;
  document.body.classList.remove("modal-open");

  if (lastFocusedElement && typeof lastFocusedElement.focus === "function") {
    lastFocusedElement.focus();
  }
}

document.querySelectorAll(".work-view").forEach(function (button) {
  button.addEventListener("click", function () {
    openProject(button.getAttribute("data-project"));
  });
});

projectModal.querySelectorAll("[data-close-modal]").forEach(function (element) {
  element.addEventListener("click", closeProject);
});

// The dialog's contact link closes the dialog before smooth scrolling.
modalCta.addEventListener("click", closeProject);

// Keep keyboard focus inside the dialog while it is open.
projectModal.addEventListener("keydown", function (event) {
  if (event.key !== "Tab") return;

  const focusable = Array.from(projectModal.querySelectorAll("button, a[href]"));
  if (!focusable.length) return;

  const first = focusable[0];
  const last = focusable[focusable.length - 1];

  if (event.shiftKey && document.activeElement === first) {
    event.preventDefault();
    last.focus();
  } else if (!event.shiftKey && document.activeElement === last) {
    event.preventDefault();
    first.focus();
  }
});

/* ---------- 4. Smooth scrolling for all in-page links ----------
   CSS already handles smooth scrolling; this adds an offset so
   headings are never hidden under the sticky navigation. */
document.querySelectorAll('a[href^="#"]').forEach(function (link) {
  link.addEventListener("click", function (event) {
    const targetId = link.getAttribute("href");
    if (targetId === "#") return;

    const target = document.querySelector(targetId);
    if (!target) return;

    event.preventDefault();

    const top = target.getBoundingClientRect().top + window.pageYOffset - header.offsetHeight;

    window.scrollTo({
      top: Math.max(0, top),
      behavior: reduceMotion ? "auto" : "smooth"
    });

    closeMenu();
  });
});

/* ---------- 5. Active navigation link ----------
   Scroll-position based, so it also works at the very bottom
   of the page and in browsers without IntersectionObserver. */
function setActiveLink(id) {
  navLinks.forEach(function (link) {
    const current = link.getAttribute("href") === "#" + id;
    link.classList.toggle("active", current);
  });
}

function updateActiveNav() {
  const offset = header.offsetHeight + 80;
  let currentId = sections[0].id;

  sections.forEach(function (section) {
    if (section.getBoundingClientRect().top <= offset) {
      currentId = section.id;
    }
  });

  // At the page bottom, always highlight the last section.
  const atBottom = window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4;
  if (atBottom) currentId = sections[sections.length - 1].id;

  setActiveLink(currentId);
}

window.addEventListener("scroll", updateActiveNav, { passive: true });
window.addEventListener("resize", updateActiveNav);
updateActiveNav();

/* ---------- 6a. Contact form validation ----------
   The form uses novalidate, so these checks give clear,
   consistent messages instead of relying on browser bubbles. */
const fields = {
  name: {
    element: document.getElementById("name"),
    error: document.getElementById("name-error"),
    empty: "Please enter your name.",
    short: "Please enter at least 2 characters."
  },
  email: {
    element: document.getElementById("email"),
    error: document.getElementById("email-error"),
    empty: "Please enter your email address.",
    short: "Please enter a valid email address."
  },
  service: {
    element: serviceSelect,
    error: document.getElementById("service-error"),
    empty: "Please choose a service.",
    short: ""
  },
  message: {
    element: document.getElementById("message"),
    error: document.getElementById("message-error"),
    empty: "Please tell us about your project.",
    short: "Please write at least 10 characters."
  }
};

function setStatus(message, type) {
  formStatus.textContent = message;
  formStatus.classList.remove("is-success", "is-error");
  if (type) formStatus.classList.add("is-" + type);
}

function clearFormErrors() {
  Object.keys(fields).forEach(function (key) {
    fields[key].error.textContent = "";
    fields[key].element.removeAttribute("aria-invalid");
  });
}

function validateField(field) {
  const value = field.element.value.trim();
  let message = "";

  if (!value) {
    message = field.empty;
  } else if (field.element.id === "email" && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value)) {
    message = field.short;
  } else if (field.element.id === "name" && value.length < 2) {
    message = field.short;
  } else if (field.element.id === "message" && value.length < 10) {
    message = field.short;
  }

  field.error.textContent = message;

  if (message) {
    field.element.setAttribute("aria-invalid", "true");
  } else {
    field.element.removeAttribute("aria-invalid");
  }

  return message === "";
}

Object.keys(fields).forEach(function (key) {
  const field = fields[key];

  field.element.addEventListener("blur", function () {
    validateField(field);
  });

  field.element.addEventListener("input", function () {
    // Clear an old status message as soon as the visitor edits a field.
    setStatus("", "");

    // Only re-check while typing if the field was already marked invalid.
    if (field.element.getAttribute("aria-invalid") === "true") {
      validateField(field);
    }
  });

  field.element.addEventListener("change", function () {
    setStatus("", "");
    validateField(field);
  });
});

const submitButton = contactForm.querySelector('button[type="submit"]');
const submitButtonHtml = submitButton ? submitButton.innerHTML : "";
const pageLoadedAt = Date.now();
const websiteField = document.getElementById("website");
const elapsedField = document.getElementById("elapsedMs");
let isSubmitting = false;

function sendContact(payload) {
  return fetch("/api/contact", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload)
  }).then(function (response) {
    return response.json().catch(function () { return null; }).then(function (data) {
      if (!response.ok) {
        const message = data && data.message
          ? data.message
          : "Sorry, we couldn't save your enquiry. Please try again.";
        const error = new Error(message);
        error.fromServer = true;
        throw error;
      }
      return data;
    });
  });
}

async function handleContactSubmit() {
  if (isSubmitting) return; // Prevent duplicate submissions.

  let firstInvalid = null;
  Object.keys(fields).forEach(function (key) {
    const field = fields[key];
    if (!validateField(field) && !firstInvalid) firstInvalid = field.element;
  });

  if (firstInvalid) {
    setStatus("Please fix the highlighted fields and try again.", "error");
    firstInvalid.focus();
    return;
  }

  isSubmitting = true;
  if (submitButton) {
    submitButton.disabled = true;
    submitButton.setAttribute("aria-busy", "true");
    submitButton.textContent = "Sending...";
  }
  setStatus("Sending your enquiry...", "");

  const payload = {
    name: fields.name.element.value.trim(),
    email: fields.email.element.value.trim(),
    service: fields.service.element.value.trim(),
    details: fields.message.element.value.trim(),
    website: websiteField ? websiteField.value : "",
    elapsedMs: String(Date.now() - pageLoadedAt)
  };
  if (elapsedField) elapsedField.value = payload.elapsedMs;

  try {
    const result = await sendContact(payload);
    setStatus(
      result && result.message ? result.message : "Thank you - your enquiry has been saved.",
      "success"
    );
    contactForm.reset();
    clearFormErrors();
  } catch (error) {
    setStatus(
      error.fromServer
        ? error.message
        : "Sorry, we couldn't save your enquiry. Please check your connection and try again.",
      "error"
    );
  } finally {
    isSubmitting = false;
    if (submitButton) {
      submitButton.disabled = false;
      submitButton.removeAttribute("aria-busy");
      submitButton.innerHTML = submitButtonHtml;
    }
  }
}

contactForm.addEventListener("submit", function (event) {
  event.preventDefault();
  handleContactSubmit();
});

// Click handling keeps validation working in sandboxed previews too.
if (submitButton) {
  submitButton.addEventListener("click", function (event) {
    event.preventDefault();
    handleContactSubmit();
  });
}

/* ---------- 6b. Scroll reveal (with a safe fallback) ---------- */
if ("IntersectionObserver" in window && !reduceMotion) {
  const revealObserver = new IntersectionObserver(
    function (entries, observer) {
      entries.forEach(function (entry) {
        if (!entry.isIntersecting) return;

        entry.target.classList.add("visible");
        observer.unobserve(entry.target); // Reveal each element only once.
      });
    },
    { threshold: 0.12 }
  );

  document.querySelectorAll(".reveal").forEach(function (element) {
    revealObserver.observe(element);
  });
} else {
  // Older browsers or reduced-motion users see everything immediately.
  document.querySelectorAll(".reveal").forEach(function (element) {
    element.classList.add("visible");
  });
}

/* ---------- 6c. WhatsApp click-to-chat ----------
   Put your own business number in data-whatsapp in index.html (digits only,
   including the country code). No number is invented in this demo.
   While it is empty, WhatsApp opens with the message ready and the visitor
   chooses the chat. Once configured, the button opens a direct business chat. */
const WHATSAPP_MESSAGE = "Hello only.moo, I am interested in your digital services.";
const whatsappBtn = document.getElementById("whatsappBtn");

if (whatsappBtn) {
  const whatsappNumber = (whatsappBtn.getAttribute("data-whatsapp") || "").replace(/\D/g, "");
  const hasWhatsappNumber = /^\d{7,15}$/.test(whatsappNumber);
  const encodedMessage = encodeURIComponent(WHATSAPP_MESSAGE);
  const whatsappUrl = hasWhatsappNumber
    ? "https://wa.me/" + whatsappNumber + "?text=" + encodedMessage
    : "https://api.whatsapp.com/send?text=" + encodedMessage;

  document.getElementById("whatsapp-help").textContent = hasWhatsappNumber
    ? "Chat with us on WhatsApp — the message is ready to send."
    : "Add your business WhatsApp number in index.html to chat directly. Until then, WhatsApp opens with the message ready to choose a chat.";

  whatsappBtn.addEventListener("click", function () {
    // Direct click keeps this working on desktop and mobile without a fake number.
    window.open(whatsappUrl, "_blank", "noopener,noreferrer");
  });
}

/* ---------- 6d. Footer year ---------- */
document.getElementById("year").textContent = new Date().getFullYear();
