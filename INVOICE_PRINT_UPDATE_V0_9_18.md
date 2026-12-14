# ShopDesk Pro v0.9.18 — Invoice printing update

## Changes

- Removed the calculated `Rate / Dozen` column completely from A4/A5 sales and purchase invoice PDFs.
- Renamed `Rate / Piece` / `Rate / Unit` to a single **Rate** column.
- **Rate** displays the sale/purchase rate saved on the invoice in the selected unit (Piece, Roll, Gazz, Set, Packet, etc.), not a separate conversion or price suggestion.
- Invoice columns are **# | Product | Quantity | Rate | Total**, with headings and **all data center-aligned**.
- Product row text enlarged to 10.6 pt (A4) and 9.2 pt (A5). Column widths rebalanced for readability.
- Pagination is explicit: each printed page has repeated shop/customer header and a page footer. Subtotal, Discount, Grand Total, Paid, Balance and the signature are **at the bottom of the page containing the last invoice item**. An otherwise blank totals-only page is not deliberately created.
- The same implementation applies to **Sale** and **Purchase** invoice printing, A4 and A5.

## Quick acceptance checklist (GitHub Windows build and physical print)

1. Sale of one Piece, one Roll and one Gazz: the `Rate` column equals each POS-entered unit rate, without a Dozen column.
2. Purchase invoice with mixed selected units: same result.
3. One-line invoice on A4 and A5: totals sit close to page bottom, below that line.
4. 15-line and 40-line invoices on A4 and A5: item rows stay centered and legible; last page contains the final product and totals at its bottom. No additional blank totals-only page.
5. Very long product names/variations and large rupee values: confirm text does not clip or overlap in Print Preview.
6. Printer dialog: choose the matching A4/A5 paper size and 100% or Fit to printable area. The code sends the selected page format with dynamicLayout=false.

## Status

Source updated and ZIP/static checks completed. Flutter SDK and a real Windows printer are not available in this environment; run GitHub Actions and print checks before customer deployment. An included preview PDF, if provided separately, is an illustration of the intended page layout, **not** a Flutter-runtime rendering.
