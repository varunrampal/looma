# Latest upgrade: Company branding

Existing databases: apply [db/009_branding.sql](db/009_branding.sql) once as the migration owner after migration 008. It adds tenant-scoped company branding, retains existing capture form colors as overrides and gives newly created forms the company color by default.

# Latest upgrade: Looma v2.0.3

Existing v2.0.2.2 installations: follow [AUTOMATION-UPGRADE.md](AUTOMATION-UPGRADE.md), applying only migration 007. Fresh installations must apply migrations 001–007 in order; previous setup guides are retained below.

# Looma v2.0.2

**Existing installations:** read [CAPTURE-UPGRADE.md](CAPTURE-UPGRADE.md) first. Do not rerun earlier migrations. For the latest feature instructions and security tests, use that guide. The original foundation setup follows as reference.

# Looma 2.0.1 — Commercial CRM Edition (development release)

Next.js App Router, TypeScript, Neon PostgreSQL, Drizzle, Neon Auth, Tailwind/custom components. Existing Vercel Pro plan and Neon free tier remain the target. This release is not production-approved. Start with `UPGRADE.md` if you have a working 2.0.0 installation.

## Included
- Responsive workspace dashboard, six live database KPI cards, list and eight-stage Kanban pipeline, native desktop drag/drop and keyboard/mobile stage menus.
- Search name, service, email and phone; stage and priority filters; 30 records/page with deterministic ordering. Board counts span all matching pages; cards are current page only. No fixed business/lead capacity cap. Native HTML controls and Lucide icons; no new drag/drop dependencies.
- Add/edit customer contact details, service, address, stage, priority, notes, quote amount and currency, follow-up date. Owner-only archive and restore (not hard delete). Exact integer-cent quote storage; CAD/USD totals separate; open quote estimates not actual revenue. Closed conversion = won/(won+lost), not a cohort conversion. Due means today or earlier in UTC, excluding Won/Lost and archived. Dates are stored without time of day.
- Existing businesses and lead IDs unchanged. New columns have safe defaults; historical events are not fabricated. Database trigger records creation, stage moves, updates, archive/restore, actor and timestamps; changed field names and old/new stages only. Latest 100 events per lead shown.
- Owner, staff and existing manager roles. Owners manage team access; staff/manager have the same lead permissions (create/read/edit/move, no archive or membership management). Staff can read archive and history. Owners use an existing colleague’s exact Looma account ID; no email invitation delivery or account-directory lookup in this release. Verify IDs out of band; a wrong ID may grant access to the wrong account. Owner can revoke access immediately for subsequent requests. No global agency-admin bypass. Ownership transfer is not implemented.
- Session identity derived server-side; transaction-local actor, forced RLS, restricted column grants, audit triggers, server-side Zod validation and optimistic revision checks on every edit/move/archive. Runtime database credential remains a trusted secret (it can set the actor context); never expose it. Auth proxy from the verified local fix is included, and SSL verify-full required.

## Fresh install (only if no existing database)
Use the instructions in `docs/v2.0.0-reference.md` for initial Neon configuration, then run `db/001.sql` followed by `db/002_crm.sql` in the same development branch, as the migration owner. Set the runtime password and use its connection string with `sslmode=verify-full`. Configure Neon Auth on development, Google shared keys for local only and localhost enabled. Copy `.env.example` to `.env.local` with real secrets. `npm install`, retain the generated lockfile, then `npm run typecheck`, `npm test`, `npm run dev`. Existing users should follow UPGRADE.md instead; **never rerun 001.sql on an existing database**.

## Release gates
`npm test` checks business helpers and source invariants; it is not a penetration test. Run `db/security-test-v201.sql` in Neon development (rollback fixtures), and complete browser tests in UPGRADE.md. Before Vercel production: successful dependency audit, production build, actual PostgreSQL tests, role/tenant attack tests, privacy review, rate limiting, backup/restore drill, monitoring, own Google OAuth credentials, and separate production credentials. Do not put real customer data in the development environment. Do not use the exposed prior database password; rotate it if not already done. No live Neon account access or npm package registry access was available during this build; actual SQL execution and semantic typecheck/build remain pending.

## Future modules
Native consent-aware enquiry capture, appointments, automated follow-ups and email, AI qualification, branding/reporting, agency administration, subscriptions/Stripe, SEO industry pages, import/export, operational readiness. Apps Script remains the functional reference, not a dependency. This release does not implement those future modules or automatically migrate historical Apps Script data.
