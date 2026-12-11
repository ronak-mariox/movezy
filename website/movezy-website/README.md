# Movezy — marketing website

Static React + Tailwind site for movezy.in: Home, About Us, Services, Download App, Contact Us and the three policy pages. Same brand palette, Poppins type and card language as the admin panel and the apps.

## Run locally

```bash
npm install
cp .env.example .env      # fill in store links, contact details, site URL
npm run dev
```

## Build

```bash
npm run build        # → dist/
```

This is a standalone project (it used to live in `admin/movezy-admin/site`). Build and deploy it on its own: publish `dist/` as a static site. The admin panel is a separate deployment from `admin/movezy-admin`.

The contact form's categories live in `src/shared/contact-categories.ts`, a copy of `admin/movezy-admin/shared/contact-categories.ts` (the admin's Website Enquiries page uses the same list). Keep the two files in sync.

`npm run build` type-checks, bundles to `dist/`, then `scripts/postbuild.mjs`:

- writes `sitemap.xml` and `robots.txt` for `VITE_SITE_URL`;
- prerenders an `index.html` per route (`about/index.html`, …) with that page's title, description and canonical, so every URL works on plain S3 and search engines see page-specific meta before JavaScript runs;
- writes `404.html` as the SPA fallback.

## SEO

- Per-page `<title>`, description, canonical, Open Graph and Twitter tags (`src/components/Seo.tsx`).
- JSON-LD: Organization, WebSite, MobileApplication, Service (per service), FAQPage (home), ContactPage, AboutPage.
- Replace `public/og-image.png` with a 1200×630 image; `public/logo.png` doubles as the favicon.

## Content that comes from the platform

- **Policies** (`/privacy-policy`, `/refund-policy`, `/terms-of-use`) load from the backend CMS (`GET /content/PRIVACY|REFUND|TERMS`). Publish only client-approved text through Content & Policies. A publication date and at least 400 visible characters are required to distinguish a full policy from bootstrap stubs. Unavailable or unpublished content shows contact/retry actions and `noindex`; no invented legal fallback is published. CMS HTML is sanitized before rendering.
- **Contact form** posts one of eight enquiry categories to `POST /contact`. The API stores the enquiry and returns its reference before waiting for SMTP, then records notification delivery flags. Enquiries remain available without SMTP through **Website Enquiries** in admin. Viewing requires `support:view`; status changes require `support:resolve` and are audited. Status changes do not send email.
- **SEO** uses one route metadata source (`src/content/page-meta.json`) for static HTML and live navigation. Startup removes static tags before React 19 hoists its current tags, preventing duplicate descriptions and canonical URLs. `postbuild` reads the same production environment files as Vite.
- **Availability** advertises Pune only. Store links, confirmed contact details and the final domain come from client-provided `VITE_*` values. Blank contacts are hidden and missing store listings show “Coming soon”. Public website booking-ID tracking, new Business/Partner/Fleet pages and analytics events remain outside this implementation's approved scope.

## Hosting on AWS (S3 + CloudFront)

> **Out of date:** the steps below describe the old setup, where this site and the admin panel were built and deployed together from `admin/movezy-admin`. Now that the site is a separate project, it needs its own deploy: publish this project's `dist/` to its own bucket, using a viewer-request function that only rewrites `/about` → `/about/index.html` (no `/admin` rules). The admin's `deploy/` folder now deploys the admin panel only.

1. Create an S3 bucket named after the domain (e.g. `www.movezy.in`), enable static website hosting with index document `index.html` and error document `404.html`, and allow public read (or use an Origin Access Control from CloudFront instead of public access).
2. Request an ACM certificate for `movezy.in` and `www.movezy.in` in **us-east-1**.
3. Create a CloudFront distribution: origin = the bucket, default root object `index.html`, redirect HTTP→HTTPS, the ACM certificate, and a custom error response mapping 403 and 404 → `/404.html` with response code 200.
4. Add the repository root's `deploy/cloudfront-rewrite.js` as a **CloudFront Function** on the default behaviour's *viewer request*. It sends `/about` to `/about/index.html` and every `/admin/...` deep link to `/admin/index.html`, so reloading an admin page (for example `/admin/orders`) works. Without it, only `/admin/` itself would load.
5. In Route 53, point `movezy.in` and `www.movezy.in` (A and AAAA alias records) at the distribution; redirect the apex to `www` (or the reverse) with a second bucket.
6. On the backend (Render), set `CORS_ORIGIN=https://www.movezy.in` and `ADMIN_BASE_URL=https://www.movezy.in/admin`. The admin panel is served only from this domain; delete the old standalone admin service on Render once the site is live.
7. Deploy:

```bash
S3_BUCKET=www.movezy.in CLOUDFRONT_DISTRIBUTION_ID=E123456789 ./deploy/aws-deploy.sh
```

The script (repository root `deploy/aws-deploy.sh`) runs the root build, uploads hashed assets with a one-year cache and HTML/metadata with no cache, then invalidates CloudFront.

## Local preview of the combined bundle

```bash
cd .. && npm run build                       # repository root → dist/ (site + admin)
python -m http.server 5180 --directory dist  # http://localhost:5180/  and  /admin/
```

During development, `npm run dev` proxies `/admin` to the admin's dev server (`npm run dev` in `admin/movezy-admin`, port 5173), which already serves itself under `/admin/`.

## Backend CORS

The public endpoints the site uses (policies, contact form, support contact) accept any origin. Everything the admin panel calls requires the site's origin in `CORS_ORIGIN` on the backend (`https://www.movezy.in`).
