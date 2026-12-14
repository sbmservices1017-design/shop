/// A4/A5 invoice print layout based on the user-supplied "invoice shahbaz.pdf".
/// The template uses ShopDesk shop profile/logo and the ORIGINAL saved invoice
/// details, not the H&M sample's hardcoded company/customer/amounts.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'commercial_core.dart';
import 'store.dart';

class ShopInvoicePrinter {
  static final _moneyFmt = NumberFormat('#,##0.00');
  static String _money(num n) => 'Rs. ${_moneyFmt.format(n)}';
  static String _qty(Object? v) {
    final n = (v as num?)?.toDouble() ?? 0;
    return n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toStringAsFixed(2);
  }
  static String _unit(String unit) => switch(unit.toLowerCase()) {
    'pcs' || 'pc' || 'piece' => 'Piece',
    'ft' => 'Feet',
    'gazz' => 'Gazz',
    'table sheet' => 'Table Sheet',
    'dozen' => 'Dozen',
    'roll' => 'Roll',
    'packet' => 'Packet',
    'set' => 'Set',
    _ => unit,
  };
  static Future<Uint8List> _generate(int invoiceId, PdfPageFormat paper) async {
    final store = Store.instance;
    final documents = await store.read('''
      SELECT d.*, coalesce(p.name, 'Walk-in Customer') party,
        coalesce(p.phone,'') phone, coalesce(p.address,'') address
      FROM documents d LEFT JOIN parties p ON p.id=d.party_id
      WHERE d.id=? LIMIT 1''', [invoiceId]);
    if (documents.isEmpty) throw StateError('Invoice not found');
    final invoice = documents.first;
    final items = await store.read('''
      SELECT p.name product, v.unit base_unit,
        coalesce((SELECT group_concat(a.name || ': ' || vv.value, ', ')
          FROM variant_values vv JOIN attributes a ON a.id=vv.attribute_id
          WHERE vv.variant_id=v.id), '') variation,
        l.qty qty, l.rate rate_paisa, l.amount amount_paisa,
        coalesce(u.unit,v.unit) unit, coalesce(u.factor,1) factor
      FROM document_lines l JOIN variants v ON v.id=l.variant_id
      JOIN products p ON p.id=v.product_id
      LEFT JOIN document_line_units u ON u.line_id=l.id
      WHERE l.document_id=? AND l.is_current=1 ORDER BY l.id''', [invoiceId]);

    final profile = CommercialCore.instance;
    final shopName = (await profile.readSetting('shop_name') ?? 'ShopDesk Pro').trim();
    final shopPhone = (await profile.readSetting('shop_phone') ?? '').trim();
    final shopAddress = (await profile.readSetting('shop_address') ?? '').trim();
    final logoPath = (await profile.readSetting('shop_logo') ?? '').trim();
    pw.MemoryImage? logo;
    if (logoPath.isNotEmpty) {
      try {
        final file = File(logoPath);
        if (await file.exists()) logo = pw.MemoryImage(await file.readAsBytes());
      } catch (_) { /* Missing logo must not interrupt invoice printing. */ }
    }
    final a5 = paper.width < 500;
    final navy = PdfColor.fromHex('#10223D');
    final gold = PdfColor.fromHex('#B89B50');
    final gray = PdfColor.fromHex('#545E6A');
    final light = PdfColor.fromHex('#E6E7EA');
    final dark = PdfColor.fromHex('#1D293B');
    // Larger invoice row fonts, including on A5 paper.
    final rowFontSize = a5 ? 9.2 : 10.6;
    final lineSmall = a5 ? 7.4 : 9.0;
    final isSale = invoice['kind'] == 'sale';
    final amount = rupees(invoice['total']);
    final paid = rupees(invoice['paid']);
    final status = paid >= amount && amount > 0 ? 'Paid' : paid > 0 ? 'Partially Paid' : 'Credit';
    final originalRows = <List<String>>[];
    var originalSum = 0.0;
    for (final i in items) {
      final qty = (i['qty'] as num?)?.toDouble() ?? 0.0;
      final rate = rupees(i['rate_paisa']);
      final total = rupees(i['amount_paisa']);
      final unit = '${i['unit']}';
      final description = '${i['product']}' +
        ('${i['variation']}'.trim().isNotEmpty ? '\n${i['variation']}' : '');
      originalRows.add([
        '${originalRows.length + 1}', description,
        '${_qty(qty)} ${_unit(unit)}',
        _money(rate),
        _money(total),
      ]);
      originalSum += total;
    }
    final discount = (originalSum - amount).abs() < 0.015 ? 0.0 : originalSum - amount;
    final doc = pw.Document();
    final headerStyle = pw.TextStyle(fontSize: a5 ? 8.7 : 10.4,
      fontWeight: pw.FontWeight.bold, color: PdfColors.white);
    final cellStyle = pw.TextStyle(fontSize: rowFontSize, color: dark);
    final margins = pw.EdgeInsets.fromLTRB(a5 ? 18 : 31, a5 ? 22 : 36,
      a5 ? 18 : 31, a5 ? 25 : 37);

    // Explicit page-sized invoice chunks keep Subtotal/Discount/Total together
    // and anchored to the BOTTOM of the page containing the final product.
    // The PDF widget MultiPage used previously could push the summary onto
    // an otherwise blank trailing page.
    final rowHeights = originalRows.map((row) {
      final approxCharsPerLine = a5 ? 24 : 31;
      final lines = row[1].split('\n').fold<int>(0, (acc, value) =>
        acc + math.max(1, (value.length / approxCharsPerLine).ceil()));
      return (a5 ? 28.0 : 31.0) + (lines - 1) * (a5 ? 12.0 : 14.0);
    }).toList();
    final contentHeight = paper.height - margins.top - margins.bottom;
    final availableForRows = contentHeight -
        (a5 ? 125.0 : 147.0) // shop header / customer section
        - (a5 ? 26.0 : 32.0) // table heading
        - (a5 ? 21.0 : 25.0) // page number / footer
        - (a5 ? 13.0 : 18.0); // layout breathing room
    final finalPageRowBudget = availableForRows - (a5 ? 160.0 : 184.0);
    if (finalPageRowBudget <= 0) {
      throw StateError('Page size is too small for ShopDesk invoice summary');
    }
    final pageRows = <List<List<String>>>[];
    var offset = 0;
    while (offset < originalRows.length) {
      var remainingHeight = 0.0;
      for (var i = offset; i < rowHeights.length; i++) {
        remainingHeight += rowHeights[i];
      }
      if (remainingHeight <= finalPageRowBudget) {
        pageRows.add(originalRows.sublist(offset));
        break;
      }
      var usedHeight = 0.0;
      var stop = offset;
      // Leave at least one product for the page which will carry totals.
      while (stop < originalRows.length - 1 &&
          usedHeight + rowHeights[stop] <= availableForRows) {
        usedHeight += rowHeights[stop];
        stop++;
      }
      if (stop == offset) stop++; // Very tall single product: still make progress.
      pageRows.add(originalRows.sublist(offset, stop));
      offset = stop;
    }
    if (pageRows.isEmpty) pageRows.add(<List<String>>[]);

    // Avoid a final page containing just one short product when preceding
    // pages have plenty of rows to share with it.
    if (pageRows.length > 1) {
      final last = pageRows.last;
      final before = pageRows[pageRows.length - 2];
      double rowCost(List<String> row) => rowHeights[int.parse(row[0]) - 1];
      var lastCost = last.fold<double>(0, (sum, row) => sum + rowCost(row));
      final minimumLastRows = math.min(5, originalRows.length ~/ 3);
      while (before.length > 1 && last.length < minimumLastRows) {
        final candidate = before.last;
        if (lastCost + rowCost(candidate) > finalPageRowBudget) break;
        before.removeLast();
        last.insert(0, candidate);
        lastCost += rowCost(candidate);
      }
    }

    pw.Widget invoiceHeader() => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (logo != null) ...[
            pw.Container(height: a5 ? 29 : 41, width: a5 ? 36 : 52,
              child: pw.Image(logo, fit: pw.BoxFit.contain)),
            pw.SizedBox(width: a5 ? 5 : 9),
          ],
          pw.Expanded(child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(shopName.isEmpty ? 'ShopDesk Pro' : shopName,
                style: pw.TextStyle(fontSize: a5 ? 13 : 17,
                  fontWeight: pw.FontWeight.bold, color: gold)),
              if (shopAddress.isNotEmpty) pw.Text(shopAddress,
                style: pw.TextStyle(fontSize: a5 ? 5.5 : 7, color: gray)),
              if (shopPhone.isNotEmpty) pw.Text(shopPhone,
                style: pw.TextStyle(fontSize: a5 ? 5.5 : 7, color: gray)),
            ],
          )),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text(isSale ? 'SALES INVOICE' : 'PURCHASE INVOICE',
              style: pw.TextStyle(fontSize: a5 ? 12 : 16,
                fontWeight: pw.FontWeight.bold, color: navy)),
            pw.SizedBox(height: 4),
            pw.Text('Invoice: ${invoice['invoice']}',
              style: pw.TextStyle(fontSize: a5 ? 7 : 9, color: dark)),
            pw.Text('${invoice['date']}',
              style: pw.TextStyle(fontSize: a5 ? 7 : 9, color: dark)),
          ]),
        ]),
        pw.SizedBox(height: 10),
        pw.Container(height: 2, color: gold),
        pw.SizedBox(height: 11),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(isSale ? 'Bill To:' : 'Purchased From:',
                style: pw.TextStyle(fontSize: a5 ? 7 : 9,
                  fontWeight: pw.FontWeight.bold, color: dark)),
              pw.Text('${invoice['party']}',
                style: pw.TextStyle(fontSize: a5 ? 7 : 9, color: dark)),
              if ('${invoice['address']}'.isNotEmpty)
                pw.Text('${invoice['address']}',
                  style: pw.TextStyle(fontSize: a5 ? 6 : 8, color: gray)),
              if ('${invoice['phone']}'.isNotEmpty)
                pw.Text('${invoice['phone']}',
                  style: pw.TextStyle(fontSize: a5 ? 6 : 8, color: gray)),
            ],
          )),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('Payment:',
              style: pw.TextStyle(fontSize: a5 ? 7 : 9,
                fontWeight: pw.FontWeight.bold, color: dark)),
            pw.Text(status,
              style: pw.TextStyle(fontSize: a5 ? 7 : 9, color: dark)),
          ]),
        ]),
        pw.SizedBox(height: a5 ? 9 : 14),
      ],
    );

    pw.Widget invoiceFooter(int page, int total) => pw.Column(children: [
      pw.Container(height: .6, color: light),
      pw.SizedBox(height: 4),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Thank you for your business - ${shopName.isEmpty ? 'ShopDesk Pro' : shopName}',
          style: pw.TextStyle(fontSize: a5 ? 5.5 : 7, color: gray)),
        pw.Text('Page $page of $total',
          style: pw.TextStyle(fontSize: a5 ? 5.5 : 7, color: gray)),
      ]),
    ]);

    pw.Widget summary() => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.SizedBox(width: a5 ? 190 : 235, child: pw.Column(children: [
        _summaryRow('Subtotal', _money(originalSum), a5, gray),
        pw.SizedBox(height: 5),
        _summaryRow('Discount', _money(discount), a5, gray),
        pw.SizedBox(height: 5),
        pw.Divider(color: navy, thickness: .75),
        _summaryRow('Grand Total', _money(amount), a5, navy, bold: true),
        pw.SizedBox(height: 7),
        _summaryRow('Paid', _money(paid), a5, gray),
        pw.SizedBox(height: 5),
        _summaryRow('Balance', _money(amount - paid), a5, gray),
      ])),
    );

    for (var pageIndex = 0; pageIndex < pageRows.length; pageIndex++) {
      final isLast = pageIndex == pageRows.length - 1;
      doc.addPage(pw.Page(
        pageFormat: paper,
        margin: margins,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            invoiceHeader(),
            pw.TableHelper.fromTextArray(
              headers: const ['#', 'Product', 'Quantity', 'Rate', 'Total'],
              data: pageRows[pageIndex],
              headerDecoration: pw.BoxDecoration(color: navy),
              headerStyle: headerStyle,
              cellStyle: cellStyle,
              headerAlignment: pw.Alignment.center,
              cellAlignment: pw.Alignment.center,
              headerHeight: a5 ? 26 : 32,
              cellPadding: pw.EdgeInsets.symmetric(
                horizontal: a5 ? 3.5 : 5, vertical: a5 ? 5.5 : 7),
              border: pw.TableBorder(horizontalInside:
                pw.BorderSide(color: light, width: .55)),
              columnWidths: {
                0: pw.FixedColumnWidth(a5 ? 17 : 23),
                1: const pw.FlexColumnWidth(3.5),
                2: pw.FixedColumnWidth(a5 ? 59 : 73),
                3: pw.FixedColumnWidth(a5 ? 73 : 103),
                4: pw.FixedColumnWidth(a5 ? 81 : 111),
              },
            ),
            pw.Spacer(),
            if (isLast) ...[
              summary(),
              pw.SizedBox(height: a5 ? 21 : 30),
              pw.Align(alignment: pw.Alignment.centerRight,
                child: pw.Container(
                  width: a5 ? 120 : 160,
                  decoration: pw.BoxDecoration(border:
                    pw.Border(top: pw.BorderSide(color: gray, width: .65))),
                  padding: const pw.EdgeInsets.only(top: 5),
                  child: pw.Center(child: pw.Text('Authorized Signature',
                    style: pw.TextStyle(fontSize: lineSmall, color: dark))),
                ),
              ),
              pw.SizedBox(height: a5 ? 10 : 13),
            ],
            invoiceFooter(pageIndex + 1, pageRows.length),
          ],
        ),
      ));
    }
    return doc.save();
  }
  static pw.Widget _summaryRow(String label,String value,bool a5,PdfColor color,{bool bold=false}) =>
    pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
      pw.Text(label,style:pw.TextStyle(fontSize:a5?7.2:10,
        color:color,fontWeight:bold?pw.FontWeight.bold:pw.FontWeight.normal)),
      pw.Text(value,style:pw.TextStyle(fontSize:a5?7.2:10,
        color:color,fontWeight:pw.FontWeight.bold)),
    ]);
  static Future<void> printInvoice(int invoiceId,{required PdfPageFormat paper}) async {
    final bytes = await _generate(invoiceId,paper);
    await Printing.layoutPdf(onLayout: (_) async => bytes,
      format:paper, dynamicLayout:false,name:'ShopDesk Invoice');
  }
  static Future<void> saveInvoice(int invoiceId,{required PdfPageFormat paper}) async {
    final bytes = await _generate(invoiceId,paper);
    final paperName=paper.width<500?'A5':'A4';
    final path=await FilePicker.platform.saveFile(
      dialogTitle:'Save $paperName Invoice',
      fileName:'shopdesk_invoice_${invoiceId}_$paperName.pdf',
      type:FileType.custom,allowedExtensions:['pdf']);
    if(path!=null)await File(path).writeAsBytes(bytes);
  }
}
