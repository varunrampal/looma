# Looma v2.0.3 — Appointments & Automation

Upgrade from the tested v2.0.2.2. Keep the same development database, authentication, and form-capture credentials. Use fictional data only. This is a test release, not a production deployment.

## 1. Back up and apply the migration

1. Stop `npm run dev` with Ctrl+C. Back up the project directory, including your private `.env.local` (store securely). Keep the existing `package-lock.json`, `.git` directory and `node_modules`. Back up the development database with an available Neon branch/export; verify that the backup can be restored.
2. Select **development** in Neon, open SQL Editor as the original database owner (`neondb_owner`), and run the entire `db/007_automation.sql` once. It creates an extension (`btree_gist`), a no-login worker role, three tables, policies, restricted functions and triggers. It does not drop or rewrite your existing CRM records. If an error occurs, use ROLLBACK and report the error; do not manually relax permissions or rerun 001–006. Confirm your branch supports `btree_gist` if extension creation fails.
3. Merge the patch's `looma` contents into your existing project, replacing matching files. The full source ZIP is available for reference. Do not delete `.env.local` or overwrite credentials. No new npm dependencies. If you have a lockfile, update only its root version to 2.0.3:

```sh
node -e "const fs=require('fs');const p=require('./package-lock.json');p.version='2.0.3';if(p.packages?.[''])p.packages[''].version='2.0.3';fs.writeFileSync('package-lock.json',JSON.stringify(p,null,2)+'\n')"
```

4. Run `npm run typecheck`, `npm test` (expect 50 passing), and `npm run dev`. Sign in at http://localhost:3000. Build verification later: stop dev and run `npm run build`. The build uses the same auth configuration. Never add owner database credentials to your app.

## 2. Calendar (works without worker credentials)

- Set business time zone in the CRM sidebar (e.g., Vancouver). Existing appointments are stored as UTC instants. Changing business time zone changes their display; existing scheduled follow-up instants are not retroactively shifted.
- Select Appointments in the sidebar, or open a lead's three-dot menu > Book appointment. Select a customer, team member, title, start/end and optional location. Choose a future weekday between 8 AM and 5 PM by default. The selected business time zone is used, not the device time zone. Ambiguous or nonexistent DST wall times are rejected.
- Choose Month, Week or Agenda. Select a day in the calendar for the day's bookings. Agenda covers 30 days; month displays a 42-day calendar grid. Search leads by name if not in the newest 100. Calendar query has a 1,000-record display threshold (not a storage cap). Narrow the date range if necessary. A visit spanning midnight with hours enforcement disabled is listed on its starting day in calendar; agenda includes overlapping visits.
- Reschedule a booking using its current revision. Cancel or complete via the confirmation controls. Completing requires that the appointment has started. The database rejects overlapping active appointments for the same assignee and a second active appointment for a lead. Two different team members can work concurrently. No recurring events or external calendar sync yet.
- Booking moves New Lead/Contacted/Qualified/Appointment Completed to Appointment Booked. Completion moves Appointment Booked to Appointment Completed; cancellation moves Appointment Booked to Qualified. Quote Sent, Won and Lost are not overwritten. Closed/archived leads cannot be newly booked. Closing or archiving a lead suppresses messages but does not automatically cancel its appointment; cancel explicitly if no longer needed. Removing staff suppresses upcoming reminder delivery for their assignment; reassign existing bookings manually. Completed and cancelled bookings remain in history.

## 3. Owner automation settings

In Appointments > Settings & automation, set working days and hours. The business owner controls settings; staff can schedule and manage bookings but cannot change automation settings. Current verified owner email is used for internal notifications and as the customer reply-to. Review the prefilled email templates before enabling customer messages. Supported placeholders: `{{name}}`, `{{business}}`, `{{appointment}}` (visit rules only). Messages are plain text. No HTML, arbitrary scripting, marketing campaigns or SMS.

Rules: new lead still untouched after 24 hours; internal lead follow-up at 9 AM local on follow-up date; appointment reminder 24 hours before (or as soon as possible for short-notice booking); after-visit follow-up 24 hours after completion; quote follow-up 3 days after entering Quote Sent. The master switch is OFF until the owner explicitly enables it. Defaults when enabled: internal reminders and appointment reminders selected; after-visit and quote follow-ups initially unchecked. Rule delays are fixed in this release. Welcome acknowledgements and initial owner notices stay in the existing lead capture form settings to prevent duplicate welcome emails.

Enabling rules schedules new events only; it does not backfill all existing leads/appointments. Change a follow-up date, transition a new lead to Quote Sent, or make a new/rescheduled booking to create a job. Rule disabling cancels pending jobs, including leases. Reopening a closed lead does not resurrect cancelled jobs. Lead closure/archive/consent withdrawal cancels applicable queued work. Customer messages require a granted contact-consent record and the original capture receipt email hash to match the current email; manually entered leads without verified consent only receive internal reminders. Rotating `CAPTURE_HASH_SECRET` can make old receipt hashes unverifiable; these messages fail closed instead of sending to an unverified address. Never expose the hash or secret. Existing capture emails still behave as before.

## 4. Central worker setup (only the platform administrator does this)

The calendar and queue generation work before configuring the worker. No business customer ever needs these keys. Do not enable real sends until SQL tests pass and you are using controlled test inboxes.

Generate a new separate password in the VS Code terminal:

```sh
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

Run on the **development** branch in Neon SQL Editor, replacing the placeholder privately:

```sql
ALTER ROLE looma_worker WITH LOGIN PASSWORD 'YOUR_NEW_WORKER_PASSWORD';
GRANT CONNECT ON DATABASE neondb TO looma_worker;
SELECT rolname,rolcanlogin,rolsuper,rolbypassrls,rolcreaterole,rolcreatedb,rolinherit FROM pg_roles WHERE rolname='looma_worker';
```

Only `rolcanlogin` should be true. Copy your working direct development connection string **locally**; replace the username with `looma_worker` and password with the new worker password. Preserve the host, database and `sslmode=verify-full`, plus any channel binding parameter. Do not change the two existing connection strings. Generate a second independent random secret using the same Node command. Add to `.env.local`:

```ini
WORKER_DATABASE_URL="postgresql://looma_worker:YOUR_NEW_WORKER_PASSWORD@YOUR_DEVELOPMENT_HOST/neondb?sslmode=verify-full&channel_binding=require"
CRON_SECRET="YOUR_NEW_RANDOM_SECRET"
AUTOMATION_SEND_ENABLED="false"
```

Use the previously configured `RESEND_API_KEY`, `INVITE_FROM_EMAIL`, and `CAPTURE_HASH_SECRET`. For real sends the Resend sender must be verified and credentials must be valid. Remove placeholders if not using Resend. Never post your secrets or screenshots of `.env.local`.

Test the connection without printing credentials:

```sh
node --env-file=.env.local -e "const {Client}=require('pg');const c=new Client({connectionString:process.env.WORKER_DATABASE_URL});c.connect().then(()=>c.query('SELECT current_user,current_database()')).then(r=>console.log(r.rows)).catch(e=>{console.error(e.message);process.exitCode=1}).finally(()=>c.end())"
```

Expected `current_user: 'looma_worker'`. Restart dev after changing env.

## 5. SQL security tests (before enabling mail)

Stop local dev and ensure no hosted worker is running against this development database. Run `db/security-test-automation.sql` as migration owner in SQL Editor. It creates fictional records in a transaction, checks scheduling, conflict prevention, owner/staff boundaries, cross-business access, restricted capture/worker roles, missing consent, persistent retry and cancellation synchronization; it ends with ROLLBACK. It temporarily defers other jobs within the test transaction, so never run it against a live database with an active worker. It does not contact Resend. If the test fails, ROLLBACK and report the exact SQL error. Rerun prior SQL security tests on development as regression checks (one at a time). Use a branch backup first.

## 6. Test actual emails safely

Start Looma locally with sending disabled. The protected endpoint can be tested using Node in a second VS Code terminal (no secrets shown):

```sh
node --env-file=.env.local -e "fetch('http://localhost:3000/api/cron/automation',{headers:{Authorization:'Bearer '+process.env.CRON_SECRET}}).then(async r=>console.log(r.status,await r.text()))"
```

Expected 200 and `enabled:false`. Without the header the endpoint returns 401. The endpoint deliberately does not claim jobs while disabled. For live mail testing, verify Resend and use only email addresses you control. Enable automation in a test workspace, create a captured lead with your test email and consent, then book an appointment in the next 24 hours during business hours so its reminder is due now. Set `AUTOMATION_SEND_ENABLED="true"`, restart dev, and invoke the same command. Verify provider acceptance in Automation history and the inbox. Run again: the same job should not send twice. Test a consent withdrawal before the worker run, a reschedule and a cancellation. Disable sending again after testing. If a provider fails, transient HTTP/network errors retry up to three attempts with a minimum 15-minute delay; definitive rejections fail. Stale leases can be reclaimed after five minutes. Retry window is capped below Resend's 24-hour idempotency lifetime. A job older than two days (customer) or seven days (internal) is cancelled on preparation. History shows latest 100 events, and `sent` means provider accepted, not inbox delivery. No automated resend of permanently failed or ambiguous-expired jobs; investigate first.

## 7. Vercel configuration (later, staging first)

`vercel.json` contains one protected cron path `/api/cron/automation`, every 15 minutes, in UTC. Vercel Pro supports subdaily cron. Cron calls production deployments of the Vercel project; use a separate staging Vercel project with only test credentials if validating cron scheduling. Set the same environment variables as the local test, appropriate real SITE_URL and production Turnstile keys; never deploy local dummy CAPTCHA keys. Initially keep sending disabled. Set CRON_SECRET in Vercel; Vercel automatically supplies the Authorization header. Configure Resend verified domain, quota alerts, privacy/legal and unsubscribe handling, and run a full build/security review before enabling real customer mail. Never point staging to a production database. The worker handles at most five jobs per invocation; a 15-minute schedule reduces database wakeups but can still keep Neon active. Monitor Neon, Vercel and Resend costs/quotas. Current capture email cap is separate, not a unified budget. No additional fixed subscription is required by this code, but actual usage may incur charges.

## 8. Limits / residual risks

- Outbound provider calls are external side effects. Consent and eligibility are rechecked just before dispatch, but withdrawal/cancellation after dispatch begins cannot recall an email. A crash after provider acceptance may leave a job ambiguous; idempotency is bounded, not an exactly-once guarantee. No real-time delivery webhook, bounce suppression or universal unsubscribe endpoint is included. Production legal and email deliverability review is required.
- Staff share the business calendar and history. Owner-only settings are enforced server-side. No public booking, Google Calendar integration, automatic staff-reassignment, arbitrary automation builder or per-rule delay editing in this version.
- This release is based on the provided full v2.0.2.2 source package. Local unpublished changes may need merging. All 50 source/helper tests passed; TS syntax checked, but package registry inaccessible here, no real PostgreSQL server or Neon credentials available; typecheck/build, live migration, email delivery and browser behavior not independently verified. Do not deploy to paying customers yet.
