# Looma v2.0.2.2 — CRM Experience Update

## Upgrade your existing installation (not a new project)

Prerequisite: v2.0.2.1 is running and migrations 001 through 005 have already succeeded. The full source is based on the previously distributed v2.0.2 archive with the privacy patch applied. Local modifications outside that release are not known to the packager; use the small patch if you have customized other files. No new npm dependencies, environment variables or paid services. The npm package version remains 2.0.2 because a four-part product release number is not valid npm semver; the product release is v2.0.2.2.

1. Stop `npm run dev` with Ctrl+C. Back up your working source and development database using your existing Neon backup/export or branch allowance. Keep secrets private. Do not clone live personal information to a test branch.
2. Extract the ZIP into a temporary folder. Open `looma/db/006_experience.sql` in VS Code. In Neon select **development** and **neondb**. Copy the entire migration into SQL Editor and Run as the original migration owner. Run it once only. If it fails, click ROLLBACK and stop. Do not rerun 001–005. The migration adds the business timezone column and a new review table, without rewriting leads, receipts or memberships.
3. Copy the contents of the extracted `looma` folder into your existing project (merge folders and replace matching source files). Keep your own `.env.local`, `.git`, `node_modules` and `package-lock.json`. If using the full ZIP, package.json is the unchanged base dependency manifest; prefer the patch if you have made local dependency changes. No npm reinstall is needed.
4. Run `npm run typecheck`, then `npm test` (40 source/helper tests expected), then `npm run dev`. Stop if typecheck fails. Do not expose credentials in terminal screenshots.
5. Sign in at localhost:3000. Open the existing workspace. On the sidebar select **Time zone**, choose the city where your business operates (e.g. Vancouver), and save. If the previous setting is UTC, the supported browser time zone is suggested. Existing and new workspaces start at UTC until the owner saves a zone. Timezone settings are shared across the team, using IANA rules including daylight saving. Due-follow-up KPIs now use the same workspace-local date. The list covers common Canada/US zones.

## What changed and how to test

- Lead name opens a dedicated right-side detail drawer, fullscreen on narrow phones. Overview shows source, received timestamp, contact, quote and follow-up. Activity shows the latest 100 existing events; Consent shows current permissions, owner-only original consent evidence (including saved notice when available), and withdrawal controls. Notes shows saved project details/internal notes; use Edit lead to change them. No fabricated historical events.
- Three dots open a compact action menu/dialog for View, Edit/follow-up, History, Consent, Mark reviewed and owner-only Archive/Restore. Existing destructive actions ask for confirmation. Stage controls and drag-and-drop remain.
- An active lead captured via a public form is highlighted until a team member deliberately clicks **Mark enquiry reviewed**. Review is shared, persists in the database, does not change stage or revision, and can be repeated harmlessly. Existing active public leads have no review records yet and initially appear unread; manual leads and archived leads do not. Opening a drawer alone does not mark it reviewed. There is no separate per-user unread inbox or undo review in this release.
- Compact contact and marketing indicators distinguish granted / denied / not recorded. For original marketing opt-in vs later withdrawal, the owner-only consent receipt clarifies the distinction where available. Staff cannot view that original owner-only receipt. Consent text in the UI is not legal advice.
- Quick Call and Email links open the device's dialler/mail client, never send automatically. The shortcuts are hidden when contact permission is withdrawn; missing permission prompts for explicit confirmation. Manual contact information remains visible in the CRM. Use fictional contacts for tests.
- Sort by newest, oldest, priority or follow-up date. Sorting takes place on the server BEFORE pagination. Empty follow-up dates come last. Search, filters, archive and Kanban remain. Board cards remain paginated.
- On a narrow browser viewport (e.g. DevTools 390px), list rows become cards rather than requiring horizontal scroll; Kanban remains horizontally scrollable. Test stage selection, details and menu on a phone.

## Security test

In Neon development SQL Editor, copy and run `db/security-test-experience.sql` as the original migration owner after 006. It creates temporary fictional fixtures through the existing capture function, exercises owner/staff/cross-tenant/public roles, and rolls back. It needs permission to SET ROLE as in prior tests; if this fails, stop and report the error rather than relaxing role privileges. Run on a quiet test branch because capture rate counters are touched within the test transaction. No email is sent. Check for the PASS result and final ROLLBACK. Rerun existing security-test-privacy.sql and security-test-invitations.sql if desired (not their migrations).

## Verification checklist

- Existing ABC Roofings, Pacific HVAC, leads, forms, team membership and invitations still load.
- Existing and newly submitted website enquiries display New enquiry. Review one; refresh; log in as staff and verify shared review state. The sales stage and revision remain unchanged. Manual enquiries have no New enquiry highlight.
- Select Vancouver and verify creation/activity timestamps and due-follow-up KPI, including dates near midnight. Staff cannot change timezone.
- Check all four drawer tabs, including original consent notice for the owner and absence of owner-only receipt for staff. Confirm withdrawal, cancel one confirmation, verify the shortcut disappears after withdrawal. Test Call/Email only with fictional contact data, cancel the client without sending.
- Sort each way across pages (30 rows per page), filter and search. Verify null follow-up dates last.
- Test desktop and phone list/board, menu, archive and restore, stage drag/drop, lead edits and activity. Run typecheck, tests, SQL security script and `npm run build` before release.

## Limits of packaged verification

The source/helper tests and TypeScript syntax transpilation were run. Full dependency-aware typecheck, Next.js build, live PostgreSQL migration/security tests and browser rendering were not run in the packaging environment because project npm dependencies and a PostgreSQL server are unavailable. Do not deploy to production until your local checks pass. Existing production-readiness items (real CAPTCHA, email delivery, credentials rotation, backups and comprehensive security review) remain outstanding.
