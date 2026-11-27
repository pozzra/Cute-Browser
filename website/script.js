// Set current year in footer
document.getElementById("year").textContent = new Date().getFullYear();

// Scroll Reveal Animation
const observerOptions = {
  threshold: 0.1,
  rootMargin: "0px 0px -50px 0px",
};

const observer = new IntersectionObserver((entries) => {
  entries.forEach((entry) => {
    if (entry.isIntersecting) {
      entry.target.classList.add("visible");
      observer.unobserve(entry.target);
    }
  });
}, observerOptions);

document.querySelectorAll(".scroll-reveal").forEach((el) => {
  observer.observe(el);
});

// Smooth Scroll for Anchors
document.querySelectorAll('a[href^="#"]').forEach((anchor) => {
  anchor.addEventListener("click", function (e) {
    if (this.getAttribute("href") === "#") return; // Ignore js links
    e.preventDefault();
    document.querySelector(this.getAttribute("href")).scrollIntoView({
      behavior: "smooth",
    });
  });
});


// Theme Toggle & Asset Switching
const themeBtn = document.getElementById("theme-toggle");
const appPreview = document.getElementById("app-preview");
const body = document.body;

function updateThemeAssets() {
  const isDark = body.classList.contains("dark-mode");
  const themeIcon = themeBtn.querySelector("i");

  if (isDark) {
    themeIcon.classList.replace("fa-moon", "fa-sun");
    if (appPreview)
      appPreview.src = "assets/image/app_preview_dark.jpg";
    localStorage.setItem("theme", "dark");
  } else {
    themeIcon.classList.replace("fa-sun", "fa-moon");
    if (appPreview)
      appPreview.src = "assets/image/app_preview_light.jpg";
    localStorage.setItem("theme", "light");
  }
}

// Check Local Storage on load
if (localStorage.getItem("theme") === "dark") {
  body.classList.add("dark-mode");
}
updateThemeAssets();

themeBtn.addEventListener("click", () => {
  body.classList.toggle("dark-mode");
  updateThemeAssets();
});

// Mobile Menu Toggle
const menuToggle = document.getElementById("menu-toggle");
const navMenu = document.getElementById("nav-menu");
const menuOverlay = document.getElementById("menu-overlay");

function toggleMenu() {
  navMenu.classList.toggle("active");
  menuOverlay.classList.toggle("active");
  const menuIcon = menuToggle.querySelector("i");
  if (navMenu.classList.contains("active")) {
    menuIcon.classList.replace("fa-bars", "fa-times");
  } else {
    menuIcon.classList.replace("fa-times", "fa-bars");
  }
}

menuToggle.addEventListener("click", toggleMenu);
menuOverlay.addEventListener("click", toggleMenu);

// Close menu when clicking links
document.querySelectorAll("#nav-menu a").forEach((link) => {
  link.addEventListener("click", () => {
    if (navMenu.classList.contains("active")) {
      toggleMenu();
    }
  });
});

// ---------------------------------------------------------------------------
// PROFESSIONAL ANIMATIONS v2
// ---------------------------------------------------------------------------
(function () {
  const prefersReducedMotion = window.matchMedia(
    "(prefers-reduced-motion: reduce)",
  ).matches;

  // --- Scroll progress + nav shrink/hide ---
  const progressBar = document.getElementById("scroll-progress");
  const nav = document.querySelector(".glass-nav");
  let lastScrollY = window.scrollY;
  let ticking = false;

  function onScrollFrame() {
    const y = window.scrollY;
    const docHeight =
      document.documentElement.scrollHeight - window.innerHeight;
    const progress = docHeight > 0 ? (y / docHeight) * 100 : 0;
    if (progressBar) progressBar.style.width = progress + "%";

    if (nav) {
      nav.classList.toggle("scrolled", y > 20);
      // Hide nav on scroll down, show on scroll up (not at very top).
      if (y > 120 && y > lastScrollY + 5) nav.classList.add("nav-hidden");
      else if (y < lastScrollY - 5 || y < 60) nav.classList.remove("nav-hidden");
    }
    lastScrollY = y;
    ticking = false;
  }

  window.addEventListener("scroll", function () {
    if (ticking) return;
    ticking = true;
    window.requestAnimationFrame(onScrollFrame);
  }, { passive: true });
  onScrollFrame();

  if (prefersReducedMotion) return;

  // --- 3D tilt on feature cards (mouse tracking) ---
  document.querySelectorAll(".feature-card").forEach(function (card) {
    card.classList.add("tilt");
    card.addEventListener("mousemove", function (e) {
      const r = card.getBoundingClientRect();
      const px = (e.clientX - r.left) / r.width - 0.5;
      const py = (e.clientY - r.top) / r.height - 0.5;
      card.style.transform =
        "perspective(800px) rotateX(" + (-py * 6).toFixed(2) + "deg) " +
        "rotateY(" + (px * 6).toFixed(2) + "deg) translateY(-8px)";
    });
    card.addEventListener("mouseleave", function () { card.style.transform = ""; });
  });

  // --- Button ripple ---
  document.querySelectorAll(".btn-primary-lg, .btn-secondary-lg, .store-btn, .btn-primary").forEach(function (btn) {
    btn.addEventListener("click", function (e) {
      const r = btn.getBoundingClientRect();
      const size = Math.max(r.width, r.height);
      const ripple = document.createElement("span");
      ripple.className = "ripple";
      ripple.style.width = ripple.style.height = size + "px";
      ripple.style.left = e.clientX - r.left - size / 2 + "px";
      ripple.style.top = e.clientY - r.top - size / 2 + "px";
      btn.appendChild(ripple);
      ripple.addEventListener("animationend", function () { ripple.remove(); });
    });
  });

  // --- Animated number counters ---
  const counters = document.querySelectorAll(".stat-number[data-target]");
  const counterObserver = new IntersectionObserver(function (entries) {
    entries.forEach(function (entry) {
      if (!entry.isIntersecting) return;
      const el = entry.target;
      const target = parseFloat(el.getAttribute("data-target")) || 0;
      const suffix = el.getAttribute("data-suffix") || "";
      const duration = 1400;
      const start = performance.now();
      function step(now) {
        const t = Math.min(1, (now - start) / duration);
        const eased = 1 - Math.pow(1 - t, 3); // easeOutCubic
        const value = Math.round(target * eased);
        el.textContent = value + suffix;
        if (t < 1) requestAnimationFrame(step);
        else el.textContent = target + suffix;
      }
      requestAnimationFrame(step);
      counterObserver.unobserve(el);
    });
  }, { threshold: 0.4 });
  counters.forEach(function (c) { counterObserver.observe(c); });
})();
