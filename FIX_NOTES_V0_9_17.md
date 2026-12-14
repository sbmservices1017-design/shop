# ShopDesk Pro v0.9.17 — Time-dependent ledger test correction

## Problem
The `ledger_payment_credit_test.dart` test made a sale/payment on 2026-10-15, then called `voidReceipt()` and expected the reversal to appear in a 2026-10-01 through 2026-10-31 report. However, `voidReceipt()` intentionally posts the reversal on the **real date of cancellation**, so a build run after October excludes that reversal from the October-only report.

## Fix
After reversal, look up the actual reversal date and extend the report's date bounds to cover that date. Assert the wallet payment account is preserved and that outstanding balance returns to Rs. 4,000. No accounting transactions, source code in `lib/`, stock calculations or UI screens were changed.

## Validation performed
- Checked the test, `Store.voidReceipt()` and ledger report date filter.
- Reproduced October outstanding Rs. 3,000 vs. lifetime outstanding Rs. 4,000 after a December reversal with SQLite.
- Source consistency, ZIP integrity, file names checks.

## Validation pending
- `flutter test` and `flutter build windows --release` require Flutter/Windows GitHub Actions execution.

## GitHub update
Upload everything inside the `ShopDesk` folder to the repository root, including `.github/workflows/windows-build.yml`. Preserve a backup of your working app and database.
