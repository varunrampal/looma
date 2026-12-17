# Mobile pricing comparison update

Apply to v2.0.3.3.1 after the pricing updates. This patch supersedes the sticky CSS, premium toggle and page scrolling patches for these three files.

1. Stop the development server (Ctrl+C) and back up your project.
2. Extract the ZIP and merge its app, components and tests folders into C:\apps\looma. Replace the matching files.
3. Run `npm.cmd run typecheck`, `npm.cmd test` (73 expected), and `npm.cmd run dev`.
4. Open /dashboard/subscription and use a phone or browser responsive mode. All three plan columns should fit at 320px and above; the feature name is above its three values. Scroll down normally; the compact prices follow the page while inside the comparison. Verify billing, differences toggle, individual categories, explanations and plan review on both layouts.

The desktop table remains unchanged. Both layouts read the same catalogue and state. No database, credentials, pricing, checkout or dependency changes. Browser layout checked in Chromium with static HTML generated from the component with mocked React hooks/icons and project CSS (without Tailwind runtime); no horizontal page overflow at 320, 375, 390, 768, 850, 851, 1024, 1440px. This is not a full Next.js or live React interaction test. Full typecheck/build and functional browser testing are still required locally.
