# Looma v2.0.3.3.1 — USD subscription pricing
Upgrade from v2.0.3.3. Back up the project, stop the server, extract the patch and merge the looma folder into C:\apps\looma. Keep .env.local, node_modules and package-lock.json. No database migration or dependency change.

| Plan | Companies | Monthly USD | Annual equivalent USD/month | Annual charge USD | Annual savings USD |
|---|---:|---:|---:|---:|---:|
| Starter | 2 | 39 | 29 | 348 | 120 |
| Professional | 4 | 59 | 49 | 588 | 120 |
| Premium | 6 | 89 | 69 | 828 | 240 |

Annual billing is selected by default. Explicit monthly billing links still work. The billing toggle synchronizes the cards, comparison, calculator and review. No CAD subscription selector remains. CAD and USD CRM quotes are unchanged. Checkout is disabled until Stripe integration; no payment or entitlement mutation was added. The trial is unchanged (14 days, 1 company). Prices before applicable taxes. Annual savings differ by plan, so the old flat 20% claim was removed.

Run `npm.cmd run typecheck`, `npm.cmd test` (70 expected), `npm.cmd run build` and `npm.cmd run dev`. Open http://localhost:3000/dashboard/subscription. Check all plan prices and totals in both billing modes, review, calculator, mobile and expired trial. Full application typecheck/build and browser checks remain local verification tasks. Historical upgrade guides describe prior releases and may contain obsolete pricing.
