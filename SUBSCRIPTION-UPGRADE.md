# Looma v2.0.3.2 — Subscription Experience

## Install
1. Verify v2.0.3.1 is installed and migration 008_entitlements.sql has already been applied. Stop the local server with Ctrl+C and back up the project folder.
2. Extract the patch. Copy the contents of its `looma` directory into C:\apps\looma, merging folders and replacing matching files. Keep `.env.local`, `node_modules`, `.git`, and `package-lock.json`.
3. No new database migration, credentials, package changes or npm install are needed.
4. Run `npm.cmd run typecheck`, then `npm.cmd test` (63 expected), then `npm.cmd run build`. If successful, run `npm.cmd run dev`.
5. Sign in and open http://localhost:3000/dashboard/subscription or click View subscription plans in the sidebar.

## Verify
- Active trial and expired trial both have working plan links; expired trial remains read-only.
- Starter, Professional and Premium show 2, 4 and 6 companies. The existing account status is displayed, not a selected company's owner's subscription. An employee can review plans for their own account only.
- Monthly and annual navigation updates the displayed amounts. Prices are provisional USD 349/499/799 monthly and annual 20% off, before taxes. Annual totals are displayed explicitly.
- Select each eligible plan to see a review and disabled Checkout unavailable button. Selection is read-only and does not activate a plan. A lower plan than the current owned company count cannot be selected normally, and direct review links show a warning.
- Signed-out direct navigation redirects to login; no other account ID is accepted by the route.
- Compare plans and expand FAQs. Check narrow mobile screen and keyboard navigation.
- Existing CRM, company switching, invitations, forms, appointments and automation are unchanged. No entitlement SQL is modified.

## Limitations and decisions
Pricing and annual discounts are provisional. Future AI, branding, reporting and support promises are displayed separately from implemented features. Professional is Recommended, not Most Popular. Stripe checkout, customer portal, subscription cancellation, invoice history and payment verification are not implemented. This page cannot take payment and must not be treated as a live purchase flow. Company creation and all restrictions continue to be controlled by migration 008. There is no upgrade payment endpoint. The account page is authenticated and noindexed; the existing public landing page is unchanged. Package version stays 2.0.3 to avoid four-part npm versions. Full typecheck/build/browser verification require the installed dependencies and local environment.
