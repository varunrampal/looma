# Looma v2.0.2.1 — Built-in privacy notice

1. Stop the development server and back up the project and development database.
2. In Neon development SQL Editor, run db/005_privacy.sql once as the original migration owner. Do not rerun earlier migrations. On error, roll back and stop.
3. Copy the files in this patch into the corresponding locations in your Looma project. Keep .env.local, package.json, package-lock.json, node_modules and .git unchanged. No new dependencies.
4. Run npm run typecheck, npm test (31 expected), npm run dev.
5. Create a form. A built-in notice is provided automatically. Check the public contact email (prefilled from your verified login; change it if needed), review the expandable notice and tick the confirmation before publishing. No URL required.
6. Open the public form in incognito. Expand the privacy notice, confirm business name and contact email, submit fictional data, check CRM and the consent receipt snapshot. Test a custom HTTPS policy via Advanced settings if desired. Existing external policy URLs remain until explicitly changed; replace any test placeholder by unchecking Use my own policy instead and saving with approval.
7. Run db/security-test-privacy.sql on the quiet development branch as migration owner; it rolls back test records. Also run the unchanged security-test-capture.sql for external-link regression.

This is a general enquiry notice, not a legal compliance guarantee or platform privacy policy. Businesses with different practices should use their own accurate notice. Built-in notice text is captured in new receipts, older receipts are not rewritten. Existing draft forms without a URL need a contact confirmation before publishing. Public contact email is deliberately displayed only after explicit approval for built-in notices. No live PostgreSQL or full TypeScript build performed in the packaging environment.
