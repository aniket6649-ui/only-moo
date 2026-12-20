# only.moo — Premium Digital Studio Website

A complete, responsive single-page website for **only.moo**, built with a premium black and gold identity and a modern luxury agency aesthetic.

## Built With

- **HTML5** — semantic structure (`header`, `nav`, `main`, `section`, `article`, `aside`, `footer`)
- **CSS3** — custom properties, CSS grid, flexbox, media queries, subtle transitions, gradient accents
- **Vanilla JavaScript** — no frameworks or libraries on the front end
- **PowerShell backend** — dependency-free HTTP server with a local JSON-lines datastore for enquiries

## Files

| File | Purpose |
|------|---------|
| `index.html` | Content and semantic structure for all seven sections |
| `style.css` | Black & gold design system, layout, responsive rules, animations |
| `script.js` | Header scroll state, mobile menu, service preselection, portfolio dialog, smooth scroll, active nav, form submission, reveal effects |
| `server.ps1` | Local HTTP server, contact API, admin auth, validation, integrations and storage |
| `start.ps1` / `stop.ps1` | Start the backend detached in the background / stop it |
| `admin.html`, `admin.css`, `admin.js` | Private owner dashboard (separate from the public design) |
| `admin-setup.ps1` | Set or rotate the owner email + secure password hash |
| `google-apps-script.gs` | Apps Script bridge that appends rows to your Google Sheet |
| `.env.local` / `.env.example` | Local integration settings (not served to visitors) |
| `config/admin.json` | Owner email + PBKDF2-SHA256 password hash (not served) |
| `data/contacts.jsonl` | Saved enquiries, one JSON object per line (not served) |
| `dev-env.ps1` | Optional mock flags for testing integrations without live credentials |
| `assets/` | Three local SVG project images used in the Our Work gallery |
| `README.md` | This guide |

## Services

The Services section contains six cards, each with an inline SVG icon, a short factual description and a **Get Started** button:

1. Website Design
2. Website Development
3. Social Media Design
4. Branding and Logo Design
5. Digital Marketing
6. Creative Design

Each Get Started button jumps to the contact form and preselects the matching service.

## Design Details

- **Type pairing:** a high-contrast system serif (Didot / Bodoni MT / Georgia) for display and a clean system sans (Helvetica Neue / Segoe UI) for body. No external font requests, so the page works offline and loads without third-party dependencies.
- **Gold is an accent only:** headings stay white; italic words, hairline rules, icons, buttons and small labels carry the metallic gold.
- **Restraint:** no parallax, glow effects or heavy decoration — just a subtle hero watermark and a large outlined footer wordmark.
- **Motion:** smooth anchor scrolling, a soft light sweep on gold buttons, and one gentle fade-up as sections enter view. Reduced-motion preferences are respected.

## Sections

1. **Home** — oversized hero headline, two CTAs, scroll cue
2. **About Us** — studio story and "how we work" panel
3. **Services** — six numbered service cards with icons and Get Started buttons
4. **Our Work** — a responsive gallery of three clearly labelled concept projects, each with its own image, category, description, View Project button and detail dialog
5. **Why Choose Us** — numbered reasons and a quote panel
6. **Contact Us** — premium contact panels, validated enquiry form, contact details and a clickable WhatsApp button that opens chat
7. **Footer** — quick links, contact info, outlined wordmark, copyright

## Contact Form

The form includes Full Name, Email Address, Select a Service and Project Details fields, plus a gold **Submit Enquiry** button.

- Validation happens in `script.js` with clear messages under each field, and again in `server.ps1`.
- Invalid fields are marked with `aria-invalid` so screen readers can announce them.
- The first invalid field receives focus on submit.
- A successful submit saves name, email, service and project details to `data/contacts.jsonl` through `POST /api/contact`, then syncs the same record to Google Sheets and sends an owner email notification.
- The submit button disables while saving and a flag prevents duplicate submissions. The server also rejects the same enquiry repeated within 60 seconds.
- Spam protection: a hidden honeypot field, a minimum fill time, and a per-IP rate limit (5 enquiries per 10 minutes by default).
- Success and error messages are shown in the existing status area without changing the design. If Google Sheets or email is not configured yet, the message says so plainly instead of claiming delivery.

## Admin Dashboard & Authentication

The private dashboard lives at `http://localhost:8000/admin` and uses its own files, so the public website design is untouched.

- **Single authorized owner:** only the email stored in `config/admin.json` can log in (currently `aniket6649@gmail.com`).
- **No public registration:** there is no signup page or API.
- **Secure password hashing:** PBKDF2-HMAC-SHA256, 210,000 iterations, random 16-byte salt. Only the hash is stored; plain text is never saved.
- **Server-side sessions:** a random 256-bit token in an `HttpOnly; SameSite=Strict` cookie (`omoo_admin`), valid for 8 hours. Logging out invalidates it.
- **Protected APIs:** `/api/admin/session`, `/api/admin/enquiries` (GET/DELETE) return `401` unless a valid session cookie is present.
- **Login throttling:** repeated failed logins from the same address are blocked with `429` for a rolling 10-minute window (8 failed attempts by default; override for testing with `ONLYMOO_LOGIN_MAX_ATTEMPTS`).
- **Features:** view all enquiries (date, name, email, service, details, Sheets status, email status), search, filter by service or date range, and delete.
- **Not served to visitors:** `data/`, `config/`, `backup/`, `.env*`, `.ps1`, `.json`, `.md`, `.gs` and log files all return `403`. Responses also send a restrictive `Content-Security-Policy`, `X-Content-Type-Options`, `X-Frame-Options` and `Referrer-Policy`.

### Set or change the owner password

```powershell
# Interactive: asks for email and password, saves only the hash
powershell -ExecutionPolicy Bypass -File .\admin-setup.ps1 -WriteConfig

# Non-interactive: generate a strong random password and save its hash
powershell -ExecutionPolicy Bypass -File .\admin-setup.ps1 -Email aniket6649@gmail.com -Generate -WriteConfig
```

Then restart the server with `start.ps1`. Never put passwords in HTML, CSS or JavaScript.

## Enabling Google Sheets live sync

1. Create or open a Google Sheet.
2. Open **Extensions > Apps Script** and paste `google-apps-script.gs`.
3. In **Project Settings > Script Properties**, add `OMOO_SECRET` set to a long random value.
4. **Deploy > New deployment > Web app**: Execute as **Me**, access **Anyone**. Copy the Web app URL.
5. Fill in `.env.local`:
   - `GOOGLE_SHEETS_WEBAPP_URL=...`
   - `GOOGLE_SHEETS_SECRET=...` (same value as `OMOO_SECRET`)
6. Restart the server. Each enquiry appends a row with Full Name, Email, Service, Project Details and Submission Date.

Until those two values are set, `/api/health` reports `sheetsConfigured: false` and the form message says Google Sheets is not configured. The Sheets code path can be tested without live credentials with `start.ps1 -Mock` (writes to `data/mock-sheets.jsonl`).

## Enabling email notifications

`.env.local` already sends owner alerts to `ADMIN_EMAIL_TO=aniket6649@gmail.com`. Delivery also needs an SMTP account (a Gmail App Password works):

1. Turn on 2-Step Verification for the sending Google account and create an **App Password**.
2. Fill in `.env.local`:
   - `SMTP_HOST=smtp.gmail.com`
   - `SMTP_PORT=587`
   - `SMTP_USER=your-sending-address@gmail.com`
   - `SMTP_PASSWORD=the 16-character app password`
   - `SMTP_USE_SSL=true`
   - `MAIL_FROM=your-sending-address@gmail.com` (must match `SMTP_USER` for Gmail)
3. Restart the server. Each enquiry emails all submitted details to `aniket6649@gmail.com`.

Until SMTP values are set, `/api/health` reports `emailConfigured: false` and the form message says email notification is not configured. Use `start.ps1 -Mock` to test the email code path without sending real mail (writes to `data/mock-email.jsonl`).

## WhatsApp Button

No phone number is invented. The button uses a click handler and opens WhatsApp with the pre-filled message:

```text
Hello only.moo, I am interested in your digital services.
```

To chat directly with your business, put your real number in `data-whatsapp` on the `#whatsappBtn` element in `index.html` (digits only, including the country code). `script.js` then builds a `https://wa.me/NUMBER?text=...` link. While `data-whatsapp` is empty, the button opens WhatsApp with the message ready and the visitor chooses the chat — no fake number is used.

No certifications, client results or experience claims are made anywhere on the site.

## How to Run

No build tools or packages are needed. Start the backend in the background:

```powershell
powershell -ExecutionPolicy Bypass -File .\start.ps1
```

Then visit:

- Public site (this computer): `http://localhost:8000/`
- Admin dashboard (this computer only): `http://localhost:8000/admin`

### Open the website on a phone or another device

`localhost` always means the device you are holding, so a phone must use this computer's Wi-Fi address (for example `http://10.114.98.170:8000/`). For that to work, run the one-time network setup **once** from PowerShell opened as Administrator:

```powershell
powershell -ExecutionPolicy Bypass -File .\network-setup.ps1
```

It reserves `http://+:8000/` for your Windows user and adds a Windows Firewall rule for TCP 8000 limited to the local subnet and to Windows PowerShell. Then start the site normally with `.\start.ps1` (not as Administrator). `start.ps1` prints the `On network:` address to type on the phone. Re-run `start.ps1` after switching Wi-Fi networks so the printed address is current.

- The admin dashboard and its API stay reachable from this computer only (`404` to other devices); the public site is what opens on the phone.
- Until the one-time setup has been run, the server safely falls back to `localhost` / `127.0.0.1` only, and `start.ps1` prints `On network: not enabled`.
- To turn network access off again, run `.\network-setup.ps1 -Remove` as Administrator, or set `ONLYMOO_LAN=0` in `.env.local`.
- Host header checking rejects unknown domain names (DNS-rebinding protection); localhost, this PC's name and LAN IP literals are accepted.

Stop it with:

```powershell
powershell -ExecutionPolicy Bypass -File .\stop.ps1
```

`start.ps1` launches `server.ps1` as a detached process, writes its PID to `data/server.pid` and logs to `data/server.log` / `data/server.err.log`, then waits until `http://localhost:8000/api/health` answers. On this computer the server answers on `localhost` and `127.0.0.1`; when the one-time network setup is active it also listens on the local network (`lanBound: true`).

Check what is configured at any time:

```powershell
Invoke-RestMethod http://localhost:8000/api/health
```

It reports `storage`, `adminConfigured`, `sheetsConfigured`, `emailConfigured` and `lanBound` (booleans only, never secrets).

For mock integration testing without live credentials:

```powershell
powershell -ExecutionPolicy Bypass -File .\start.ps1 -Mock
```

Opening `index.html` directly still works for browsing, but the form needs the server to save anything.

## Navigation

Every navigation link is an in-page anchor with a matching ID:

| Link | Target |
|------|--------|
| Home | `#home` |
| About Us | `#about` |
| Services | `#services` |
| Our Work | `#work` |
| Why Choose Us | `#why` |
| Contact Us | `#contact` |
| Back to top | `#top` |

JavaScript adds a scroll offset so the sticky header never covers a heading. The active navigation link updates on scroll, including at the bottom of the page.

## Responsive Behaviour

| Screen | Layout |
|--------|--------|
| Laptop (> 1050px) | Three-column card grids, two-column editorial sections |
| Tablet (860–1050px) | Two-column cards, stacked editorial sections, footer in two columns |
| Mobile (< 860px) | Hamburger menu, single-column content, full-width buttons |

The mobile menu closes via a link, the Escape key, or a tap outside the panel.

## Customizing

- **Colors, fonts, spacing:** edit the variables in the `:root` block at the top of `style.css`.
- **Copy:** edit the text directly in `index.html`.
- **Service icons:** each card contains a small inline SVG. Replace the paths inside `<svg>` to change an icon.
- **Concept artwork:** the work thumbnails are local SVG files (`assets/work-noir-brand.svg`, `assets/work-aster-web.svg`, `assets/work-solstice-campaign.svg`) referenced by `<img>` in `index.html` — replace those files or paths with your own images if you prefer.
- **Contact details:** replace the example email, phone placeholder and social URLs in `index.html`. Set your WhatsApp number in `data-whatsapp` as described above.
- **Form storage:** view saved enquiries in `data/contacts.jsonl`. For a public deployment, point `POST /api/contact` at a hosted database or managed form service and keep the same response shape.

## Notes

- If JavaScript is disabled, all content and navigation still work — only the fade-up effects, form validation and saved submission messages are skipped.
- The portfolio images in `assets/` are lightweight local SVG mockups created for the concept projects. They load instantly, need no external requests and are clearly labelled as demo work rather than client results.
- The site works in modern browsers. If `IntersectionObserver` is unavailable, all content is shown immediately instead of being hidden.
