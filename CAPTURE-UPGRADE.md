# Looma v2.0.2 — Lead Capture Engine

## What changes
This full source package overlays the tested v2.0.1 email-invitation release, including the earlier lead insert hotfix and proxy.ts. No new npm dependencies. It adds an owner-only form builder, hosted form `/f/<id>`, copyable iframe embed, public JSON POST `/api/capture/<id>` (intended for the hosted form), Turnstile verification, rate limits, duplicate suppression, consent evidence and withdrawal, source/campaign tracking, submission and closed-lead conversion analytics, and optional Resend notifications.

## 1. Back up first
Stop the local server (Ctrl+C). Copy your existing Looma folder to a safe backup; keep `.env.local` private. Save a database backup/branch snapshot using Neon subject to plan quotas. Do not use real data for this upgrade test. Check that your selected branch is **development**, not production. If a backup branch copies real data in future, restrict access and sanitize it before testing.

## 2. Upgrade the existing development database
In VS Code, open `db/004_capture.sql` from this new ZIP. Copy the entire file into the Neon SQL Editor for development, `neondb`, using the original database owner. Run it once. It adds columns and three tables, indexes, policies and functions, and creates a new restricted SQL role `looma_capture` (initially NOLOGIN). No old tables or rows are dropped or overwritten. If the migration fails, click ROLLBACK, inspect the error, and do not rerun earlier migrations. This assumes migrations 001, 002, 003 have already completed on that branch. Do not run 001/002/003 again. Do not edit the role in the Neon UI to grant elevated access.

### Create a separate password for the public capture role
In your local VS Code terminal run `node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"`. Keep the value private. In Neon SQL Editor on the development branch run:
```sql
ALTER ROLE looma_capture WITH LOGIN PASSWORD 'REPLACE_WITH_NEW_RANDOM_PASSWORD';
GRANT CONNECT ON DATABASE neondb TO looma_capture;
```
Use a distinct secret, not your `looma_runtime` password. SQL editor history can contain the password query; do not share screenshots/history. Prefer a secure psql password-setting workflow for production. Verify:
```sql
SELECT rolname,rolcanlogin,rolsuper,rolbypassrls,rolcreaterole,rolcreatedb,rolinherit
FROM pg_roles WHERE rolname='looma_capture';
```
Expected: `looma_capture`, `t`, then all `f`. The role may not appear in the console's Roles list because SQL created it. It must never have `neon_superuser` membership or privileges on CRM tables.

## 3. Replace application files
Extract ZIP to a temporary folder. Copy the contents of its `looma` directory into the existing project, replacing matching source files. Keep `.env.local`, `node_modules`, `.git` and `package-lock.json`. Do not overwrite your environment with `.env.example`. If you made other local customizations, compare and merge them first. The package deliberately excludes secrets and the lockfile; it retains the package manifest dependency list from your tested release. Update only root version in the local lockfile:
```bash
node -e "const fs=require('fs');const p=require('./package-lock.json');p.version='2.0.2';if(p.packages?.[''])p.packages[''].version='2.0.2';fs.writeFileSync('package-lock.json',JSON.stringify(p,null,2)+'\n')"
```
If the lockfile is missing, run npm install to generate one; review the resulting versions. Commit the lockfile, never `.env.local`.

## 4. Add environment variables
Keep `DATABASE_URL` (looma_runtime), `NEON_AUTH_BASE_URL`, `NEON_AUTH_COOKIE_SECRET`, `SITE_URL`, and existing mail variables unchanged. In `.env.local`, add:
```ini
CAPTURE_DATABASE_URL="postgresql://looma_capture:NEW_CAPTURE_PASSWORD@YOUR_DEVELOPMENT_HOST/neondb?sslmode=verify-full&channel_binding=require"
CAPTURE_HASH_SECRET="NEW_RANDOM_64_HEX_CHARACTER_SECRET"
TURNSTILE_SITE_KEY="1x00000000000000000000AA"
TURNSTILE_SECRET_KEY="1x0000000000000000000000000000000AA"
CAPTURE_TEST_MODE="true"
```
`CAPTURE_DATABASE_URL`: copy your existing DATABASE_URL locally and change only username and password to the new looma_capture credentials. Retain the same branch hostname, DB, SSL and other parameters. `CAPTURE_HASH_SECRET`: run the random command above again; use a new independent secret. It protects stored IP-bucket keys and dedup fingerprints. Keep it stable across deployments (rotating it resets dedup matching and IP buckets). Never expose any secret to browsers or screenshots.

The two shown Turnstile keys are Cloudflare **publicly documented dummy testing keys**, not real credentials. This test mode works only with `npm run dev` on localhost (not Vercel, not production build). It still makes the Siteverify call but skips hostname/action checks for the dummy response. Test submissions share one localhost IP bucket. Do not use real enquiries or deploy test keys. Official docs: https://developers.cloudflare.com/turnstile/troubleshooting/testing/ and https://developers.cloudflare.com/turnstile/get-started/server-side-validation/ .

Test the new restricted connection without printing its URL:
```bash
node --env-file=.env.local -e "const {Client}=require('pg');const c=new Client({connectionString:process.env.CAPTURE_DATABASE_URL});c.connect().then(()=>c.query('SELECT current_user,current_database()')).then(r=>console.log(r.rows)).catch(e=>{console.error(e.code||e.name);process.exitCode=1}).finally(()=>c.end())"
```
Expected `current_user: 'looma_capture'`, `current_database: 'neondb'`.

## 5. Typecheck, tests and launch
```bash
npm run typecheck
npm test
npm run dev
```
28 automated helper/source tests passed in the build environment. These are not substitutes for DB or browser tests. Open http://localhost:3000, sign in as owner, select ABC Roofings and click **Lead capture forms** on the sidebar.

## 6. Create the first form
Title: Request a free roofing quote. Description: Tell us about your project. Choose a colour and add one service per line, such as Roof repair, Roof replacement, Roof inspection. Toggle optional fields. Keep enquiry contact consent required. Optional marketing consent is separate, unchecked by default, and recorded only; this release never sends marketing. To publish, enter a real HTTPS privacy-notice URL for the business. For development with fictional data only, `https://example.com/privacy` can be used as a placeholder; it is NOT a valid privacy notice for real customers. Enable **Publish form**, then Save form. Open the hosted URL in an incognito tab without signing in. Complete the challenge and submit fictional data. A new lead should appear in the correct CRM workspace after refresh; verify source and consent. In the owner dashboard, revisit the form analytics to inspect receipt, source, mail status and consent snapshot. Draft/unpublished forms should return 404 and reject submissions. Publishing again preserves the URL. A browser opened before an edit must refresh because the revision is checked.

## 7. Test the embed and source
Copy the iframe snippet from the form builder and paste into a local HTML file or a development website. For a simple local HTML test, save `test-embed.html` outside the project, paste the iframe, open the file in the browser while Looma runs, and test. If a browser blocks file-origin embedding, use a local HTTP server or a second test website. The hosted iframe submits to Looma, so customer websites need no database key, JS library or CORS exceptions. Adjust iframe height to fit fields and mobile layout (default 1050 pixels). Set `?utm_source=website&utm_campaign=spring` on hosted links, or append `&utm_source=website&utm_campaign=spring` after `?embed=1` in the iframe. Source labels are self-reported and not verified attribution. A direct third-party POST integration is not supported in this release; use the embed.

## 8. Email delivery
Uses existing `RESEND_API_KEY` and `INVITE_FROM_EMAIL` from the invitation upgrade. The verified sender must be authorized by Resend; no new provider required. Notifications go to the verified owner email recorded when the form is saved. Customer acknowledgement is off by default, must be enabled by owner and requires contact consent. It is a fixed transactional message, no marketing or arbitrary visitor-provided content. No key means mail is skipped; failed sending does not roll back leads. The receipt shows pending/skipped/sent/failed; sent means provider accepted, not inbox delivery. There is no durable retry worker or delivery webhook in this release; pending after a crash is possible. Do not enable acknowledgements or automatic email in live use until sender, quota, privacy and abuse controls have been tested. Resend quota applies across capture and invitations. To reduce email-relay abuse the application caps capture email attempts at 100/day UTC across forms; one customer acknowledgement per address per form per rolling 24h, with a generic fixed message. No charge guarantee if provider usage exceeds plan. Test in a verified sending environment using addresses you own. Acknowledgement doesn't prove address ownership.

## 9. Run security SQL
Open `db/security-test-capture.sql`, copy into Neon development SQL Editor, run as original migration owner. It uses fictional fixtures and rolls back all changes, with no external emails. Expected result: `PASS: capture security assertions; rolling back`. Check all result tabs for errors; ROLLBACK on failure. Requires original owner can SET ROLE both restricted roles. If role switch is denied, stop and report the error; do not grant role membership to the app or broaden permissions. Run `db/security-test-v201.sql` and `db/security-test-invitations.sql` separately for regressions (each rolls back). On a quiet development branch, verify the public test can exercise quotas without affecting other testers. The SQL tests are included but not run against a live PostgreSQL server in the build environment.

## 10. Manual verification checklist
- Existing businesses, leads, staff invitations, archive/restore, pipeline, editing and sign-out work as before.
- Owner can save, publish, edit and unpublish; staff cannot enter owner form editor URL or mutate it.
- Public form loads without a session; draft/unknown form is inaccessible.
- Submit fictional lead to ABC Roofing; Pacific HVAC sees neither record nor receipt.
- Try empty required fields, unchecked consent, unlisted service, altered revision and missing/invalid CAPTCHA; no lead is saved.
- Repeat identical normalized enquiry with a fresh challenge within 10 minutes; only one lead, duplicate counter rises, no second email. Change details to create a different legitimate enquiry.
- Use embed and UTM link; verify source, campaign, last-30-day counts and closed conversion after marking a lead Won.
- Marketing opt-in unchecked means false; check only when appropriate. Owner can withdraw contact/marketing consent from CRM; evidence stays intact and audit revision increases. Manual leads show consent not recorded; this version does not obtain retroactive consent.
- Set owner and customer mail delivery on; use addresses you own and inspect receipt statuses and inbox. Test no key or invalid provider config: lead survives, mail skipped/failed.
- 11 valid requests from same form/IP in a fixed 10-minute bucket must reject the 11th; test in development only, with fictional data, after previous tests so you don't exhaust the bucket.
- Run `npm run build` to check compilation. Public capture is dynamic; dummy keys are rejected at production runtime. To run `npm start` and test capture, use real Turnstile credentials on a properly configured hosted staging environment. Test actual production Turnstile on a hosted staging deployment before any public launch.

## 11. Before Vercel launch (not performed by this upgrade)
- Use a separate staging deployment/Neon branch and branch-specific credentials; never let preview deployments write production.
- Create a managed Turnstile widget at https://dash.cloudflare.com/ (Turnstile). Register the Looma hostname serving the iframe, not each embedding website. Put real site and secret keys into Vercel env, set `CAPTURE_TEST_MODE=false`, and set `SITE_URL=https://YOUR-LOOMA-HOST` exactly (no subpath). Public API validates that origin, trusted Vercel IP header, hostname and action. Visit that canonical hostname, not alternate preview URL. Use Vercel's normal direct ingress; custom reverse proxies require re-evaluating trusted IP behavior. Turnstile's real token is single-use and expires in 5 minutes. Browser-only test keys are forbidden on Vercel.
- Set real Resend sender and key, configure Neon Auth trusted domain and OAuth credentials. Run migrations 001–004 once in order on a fresh production DB; existing production DBs require migration status inspection first. Create both restricted role passwords separately; do not copy development passwords.
- Configure Vercel Firewall/rate limiting at `/api/capture/*` and `/f/*` to limit invalid requests before application/Turnstile/DB cost. Built-in DB quota counts only valid challenge/valid payload submissions: 10 per form/IP/10 min, 100/form/hour, 1,000/global/hour, fixed windows. These are abuse controls, not CRM lead-storage limits; tune after legitimate load testing. A global quota can affect other tenants during abuse. Old rate buckets are pruned on accepted requests after 2 days; arrange regular retention maintenance in production.
- Protect secrets and enforce spend alerts. Configure backups, restoration tests, log review, uptime and email retry handling. Real PII needs a privacy notice, retention/deletion and lawful basis review, including marketing requirements for Canada/US. The consent receipt stores the notice URL and wording, not an archived copy of the external notice; maintain versioned notices separately. Fingerprints are pseudonymous, not anonymous. Do not treat this as a compliance certificate.

## Deliberate limitations
Customizable fixed field set, not arbitrary custom fields or drag-and-drop form layout; brand uses title, business name and colour (no logo upload). Analytics report submissions, duplicate suppression, source, daily counts and current CRM closed conversion, not page views or visitor conversion. No arbitrary API clients, form deletes, customer email ownership verification, SMTP retry queue, outbound marketing, or automatic consent-based follow-up yet. No real production or paid service configured by this package. Existing CRM and invitation code retained except source/consent display and owner controls. Neon free-tier capacity is finite; monitor usage.
