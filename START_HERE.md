# A-6 Project — Quick Start

## Cloud FreshTrack Inventory (deployed)

Open the canonical [Expiry-Aware production URL](https://expiry-aware-food-inventory-priorit.vercel.app/). The alternate [FreshTrack URL](https://freshtrack-inventory.vercel.app/) is registered under the separate `freshtrack-inventory-legacy` Vercel project; current Vercel metadata shows a different READY deployment there, so do not assume the two URLs serve the same release. On 18 December 2026, the primary deployment was READY at commit `10f44dc0cb601898e48414eeec96316a92126423`. The alternate URL's HTTP content and both sign-in flows were not rechecked during this audit. Keep the legacy project for rollback until an approved alias migration is verified. The app source includes Google sign-in, email/password, inventory, expiry alerts, FEFO/FIFO issuing, movements, reports and backup/restore.

Earlier Supabase/Vercel preflight notes reported Google enabled and authorization redirects for both hostnames; those are historical checks, not a fresh test of the current separate project assignments. The final interactive Google consent and signed-in inventory workflow still need a dedicated-account smoke test; do not mistake an authorization redirect for a completed login.

## Local application: FreshTrack website

1. Extract the complete ZIP into a writable folder.
2. Install Node.js 18 or later if it is not already installed. The website has no third-party runtime dependencies and requires no `npm install`.
3. Double-click the root-level `START_WEBSITE.bat`.
4. Keep the server terminal open and use `http://127.0.0.1:4173` in your browser.
5. Choose **Try demo data** only to practice with fictional records. For real stock, use **Add batch** or **Inventory → Import CSV** and enter the actual label dates and quantities.
6. Use **Settings & backup** to download a full JSON backup and to restore a previous backup if required.

The website saves its stock and movement history in `website\data\inventory.json`; the previous valid state is stored at `website\data\inventory.json.bak` after a change. Keep the project folder writable and back up important inventory data. The website is local-only: there is no login or shared cloud database, and it must not be exposed directly to the public internet.

The C command-line app stores its data separately under root `data\`; its records do not automatically sync with the website. If the C app reports malformed saved inventory, or the inventory file is missing while its backup exists, do not delete either file: copy both `data\inventory.csv` and `data\inventory_backup.csv` somewhere safe, then restore a known-good CSV backup to `data\inventory.csv` before restarting. The app now refuses to save a partial load over the original file or silently initialize an empty inventory when a backup is present.

## Secondary application: C11 command-line version

1. Ensure GCC is installed and available as `gcc` on PATH.
2. Double-click `START_INVENTORY_APP.bat`.
3. Use menu option `1` to receive stock, `2` to view it, `4` to issue using FEFO, and `5` to review expiry alerts.

## Data-structure experiments

- `RUN_QUICK_DEMO.bat` runs the short test/simulation flow.
- `RUN_FULL_DEMO.bat` runs the full synthetic benchmark and policy experiment.

The benchmark inputs are synthetic research data; do not confuse them with your actual inventory records.

## Website test suite

From the `website` folder run `npm test`. The current website package contains 29 automated tests covering validation, expiry rules, FEFO/FIFO allocation, concurrency, backup recovery (including a missing primary inventory file), CSV behavior, API integration, and persistence across process restart. The last verified run for the source commit is [GitHub Actions run 38158044856](https://github.com/Pappu246/expiry-aware-food-inventory-prioritization/actions/runs/38158044856).