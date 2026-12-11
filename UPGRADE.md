# Upgrade Looma 2.0.0 → 2.0.1 (Windows / VS Code)

## 1. Preserve your working installation
1. Stop `npm run dev` with Ctrl+C. Make a local backup copy of your existing Looma folder, including `.env.local` and `package-lock.json`. Keep it private; do not upload secrets. If using Git, commit the working non-secret files and create a branch.
2. In Neon, select `development`. Note your current businesses/leads in Tables. Use Backup & Restore or a temporary backup branch if your allowance permits; otherwise export a private backup using pg_dump with migration-owner credentials. Never use production for these tests. Ensure the backup can be restored before applying schema changes. Do not copy real production data into dev.
3. Do not create a new Neon project, reset roles or recreate authentication. Use the existing development branch and credentials.

## 2. Upgrade the database first
Open the extracted 2.0.1 folder in VS Code, then `db/002_crm.sql`. Copy its entire contents to Neon → development → SQL Editor (neondb, original migration owner). Click Run once. This transaction adds CRM columns, indexes, policies, triggers and the activity table. It does not remove existing businesses, leads or members. Old leads have Medium priority, CAD, empty contact/notes fields and no quote/follow-up date. Existing stage and IDs remain unchanged. On an error, click ROLLBACK and send the error without credentials. Do not manually grant broad permissions or rerun 001.sql. Verify new columns and activity table in Tables.

## 3. Upgrade the local source without losing settings
Extract the ZIP to a temporary folder. Inside it is `looma/`. Copy its *contents* into your existing Looma project folder (merge folders, replace existing source files when prompted). The archive contains no `.env.local`, node_modules, package-lock.json or Git metadata, so your existing copies should remain. Do not delete them. If you customized any source after 2.0.0, compare those changes against the upgrade first.

Files changed/added: app/dashboard/page.tsx, actions.ts, crm-client.tsx, app/globals.css, lib/schema.ts, lib/db.ts, lib/crm.ts, lib/crm-helpers.ts, proxy.ts, .env.example, package.json, tests/source.test.mjs, tests/crm.test.mjs, db/002_crm.sql, db/security-test-v201.sql and documentation. Auth handler/login and marketing routes remain unchanged.

Dependencies have not changed. Keep your current working node_modules and package-lock.json. To synchronize the version metadata in your existing lockfile without resolving new packages, run this in VS Code terminal in your project root:

```
node -e "const fs=require('fs');const p=require('./package-lock.json');p.version='2.0.1';if(p.packages?.[''])p.packages[''].version='2.0.1';fs.writeFileSync('package-lock.json',JSON.stringify(p,null,2)+'\n')"
```

If node_modules is missing, run `npm ci` with your existing lockfile. A fresh install without a lockfile uses npm's current stable tags, and may require compatibility fixes; do not unnecessarily upgrade the already-working dependency versions. Check `npm audit` before deployment; do not blindly use `npm audit fix --force`.

## 4. Check your environment
Keep all four existing `.env.local` settings: DATABASE_URL (looma_runtime, development hostname, sslmode=verify-full, preserve other parameters), NEON_AUTH_BASE_URL (development Auth URL), NEON_AUTH_COOKIE_SECRET and SITE_URL=http://localhost:3000. The new proxy.ts includes your working Google callback fix. Don't paste real secrets into chat. Rotate the previously exposed password if not already rotated.

## 5. Run checks and launch
```
npm run typecheck
npm test
npm run dev
```
Expected: 12 automated tests pass; Node 22 may print experimental type-stripping warnings. If typecheck or tests fail, stop and share sanitized output. Open http://localhost:3000. Sign in as the primary user. ABC Roofings and Andrew should still exist; sign in as the secondary user and verify Pacific HVAC and Michael still exist.

## 6. Run database security assertions
Open `db/security-test-v201.sql` (NOT 001.sql or 002_crm.sql) and paste into Neon development SQL Editor. Run as original migration owner with permission to SET ROLE looma_runtime. The SQL tests create fictional fixtures and roll back. Expect `PASS: CRM database security assertions completed; rolling back fixtures`, followed by ROLLBACK. If any statement fails, click ROLLBACK and share sanitized output. Tests cover owner/staff reads and writes, cross-tenant denial, self-grant/escalation, staff archive denial, immutable tenant ID, revision checks, audit integrity, revocation and anonymous access. These are not a full security audit.

## 7. Browser acceptance tests
1. Existing records and workspace names survive. Create a new test lead, with email, phone, address, notes, High priority, CAD 1234.56 and a follow-up date. Refresh and check all fields. Edit it and check activity.
2. Open Board, drag lead from New Lead to Contacted; refresh. On a narrow/mobile screen change stage with its menu. Confirm history records the move. Mark Won/Lost and verify KPIs. Add a USD quote and ensure currencies are not summed together.
3. Test search, priority/stage filters, clear, and pagination (create >30 fictional leads if needed). Board shows only the same page of leads. Try `%` and `_` as literal searches.
4. Archive a lead as owner, verify it is absent from active list, switch to Archive and restore. Verify history. Open the same lead in two tabs, save in one then attempt stale save in the other; expect conflict message.
5. Sign in to the second Google account in incognito. Confirm only its workspace is visible. Copy first account's workspace URL into second session; expect Workspace unavailable. Sign out and visit /dashboard; expect login.
6. Second account: copy account ID in sidebar. First account: Team access → paste exact ID → Staff → Grant access. Second account: refresh, select ABC Roofings, add/edit/move a fictional lead. It must not show Team access or Archive action buttons. First account revokes membership via Team access → Remove access → Apply. Refresh second account and verify ABC Roofings is gone; its own Pacific HVAC remains.
7. Verify layout at 375px width; keyboard Tab, native dialog Escape, stage dropdown and mobile sidebar. Check browser console for errors. Run `npm run build` after testing, and review `npm audit`.

## Rollback
If SQL migration fails before COMMIT, click ROLLBACK. If source upgrade fails after SQL succeeds, keep the migrated database and restore the backed-up 2.0.0 source (including working proxy). Old insert/select operations remain compatible with added defaults and audit trigger. Do not drop columns or roles to downgrade. For a full database rollback, restore the verified pre-upgrade backup to a separate branch and switch credentials only after checking it. This can discard writes made after the backup, so do not do it on live data without reconciliation.

## Limits and decisions
30 leads/page (not storage limit); latest 100 activity records shown; no permanent lead deletion; staff and manager currently share permissions; manual account-ID membership rather than email invites; UTC follow-up date reference; no appointments or email automation yet. This is a development upgrade, not a commercial launch approval. No extra paid dependencies required; Neon/Vercel usage charges still depend on actual consumption.
