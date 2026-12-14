# v0.9.16 — New feature acceptance

**Source inputs**: `HM_Asaan_Material_Cost_Calculator_Windows_FIXED.zip` (original PySide6 algorithm); `invoice shahbaz.pdf` (A4 invoice visual).

### Independent cost estimator

- The original Windows attachment is **Python/PySide6 source** and cannot be placed inside a Flutter app as another executable. Its formulas have been ported to an isolated Flutter page.
- Raw material input fields: name, purchase total, stock quantity, unit (Pieces/Dozen/Gross/Gram), weight per Gross for grams, pieces consumed per finished item.
- Result: raw material cost per piece, total cost per dozen after packing/other charges, per-piece final cost, maximum production and leftover material value.
- Saved estimate history is its own JSON file under Documents. It is NOT attached to ShopDesk's SQLite business transactions or to stock/POS/accounts.
- Original default material rows are present as defaults.

### Invoice paper sizes and design

- Invoice Preview -> Save A4/A5, Print A4/A5. Works for Sales and Purchases.
- Gold divider, navy table header, customer/supplier, invoice number/date, quantity/unit, rate per piece/unit, per dozen (when appropriate), total, discount, amount paid, due and signature. Actual Shop Profile logo/name/contact.
- For feet-based products rate-per-dozen is N/A rather than a wrong conversion.
- Long invoices paginate for the chosen paper size rather than extending beyond the paper edges. Printer settings must match A4 or A5.

### Dozen

- Separate `Dozen` packing choice in Product Comes As: factor 12.
- Opening 2 Dozen -> 24 base pieces. Sell 5 loose pieces -> 19 base pieces.
- POS can select Dozen or Piece; unit factor is stored on each document line.

### Regression

1. Open existing shop data. Existing stock and ledger balances must remain unchanged.
2. Calculator saved estimates must not create any sales, purchases, stock, receipts, or journal rows.
3. 2 Dozen purchased -> 24 pieces; 5 loose sold -> 19; returns restore quantity.
4. Print sale/purchase invoices as A4 and A5. Verify exact paper size, margins, logo, table, totals and long-page pagination.
5. Verify existing older POS, stock adjustment, payroll, permissions and licensing tests.

**Unverified**: Flutter compilation, automated tests, real printers and Windows EXE.
