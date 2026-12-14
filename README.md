# WLF Electrical Solution v3.4.0

One workspace for lift electrical R&I at Walton: Component Selection, Calculations (incl. Walton Standard solar),
Troubleshooting (NICE3000+, MOT, MOTCUBE, NICE900, NBSL G220), Technical Support with chat and auto check,
Lift History, Problem Analysis, R&I Team Activity, R&I Project Manager, Documents Links, Damage Demand,
Damage Repair, Damage Waste, Supplier Claim, QMS lift records, Admin Panel, Announcements and User Management.

Design & Developed by Md. Saiful Islam - Lift Electrical R&I

## How it is built
- Front end: plain HTML, CSS and JavaScript PWA in `web/`; built into `dist/` and published by GitHub Pages
  (`.github/workflows/pages.yml` builds, runs every test, then deploys).
- Back end: Supabase (PostgreSQL with RLS, Auth, Storage, Realtime, Edge Functions).
  - SQL: `supabase/01_SETUP.sql` and `supabase/UPDATE_*.sql` (order in `SQL_RUN_ORDER.txt`).
  - Edge Functions: `supabase/functions/wlf-maintenance`, `wlf-admin`, `wlf-push` (Verify JWT off).
- Connection settings for the front end: `web/config.js` (public URL and publishable key only; never a secret key).

## Commands
- `npm ci`, then `npm run build`
- `npm test` runs the logic and SQL tests on PostgreSQL 16; `npm run test:e2e` runs the browser test.

## Documents
- `handover/`: install from zero, move to another Supabase or GitHub account, secrets, self-hosting (English).
- `docs/DEVELOPER_GUIDE.md`, `docs/BACKUP_AND_RESTORE.md`, `docs/SETUP_BN.md`, `docs/CHANGELOG.md`.
- `START_HERE_V340_BN.html`: the latest update guide (Bangla).
