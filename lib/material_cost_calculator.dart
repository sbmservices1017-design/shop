/// Standalone material costing calculator, ported from the supplied H&M
/// Asaan Material Cost Calculator (PySide6). No ShopDesk stock/accounting calls.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

class _MaterialRow {
  final name = TextEditingController();
  final cost = TextEditingController();
  final stock = TextEditingController();
  final gramsPerGross = TextEditingController();
  final used = TextEditingController();
  String unit = 'Pieces';
  _MaterialRow([String initialName = '', String initialUsed = '']) {
    name.text = initialName;
    used.text = initialUsed;
  }
  void dispose() {
    name.dispose(); cost.dispose(); stock.dispose();
    gramsPerGross.dispose(); used.dispose();
  }
  Map<String, dynamic> toJson() => {
    'name': name.text, 'cost': cost.text, 'stock': stock.text,
    'unit': unit, 'gramsPerGross': gramsPerGross.text, 'used': used.text,
  };
  factory _MaterialRow.fromJson(Map<String, dynamic> m) {
    final row = _MaterialRow();
    row.name.text = '${m['name'] ?? ''}';
    row.cost.text = '${m['cost'] ?? ''}';
    row.stock.text = '${m['stock'] ?? ''}';
    row.unit = '${m['unit'] ?? 'Pieces'}';
    row.gramsPerGross.text = '${m['gramsPerGross'] ?? ''}';
    row.used.text = '${m['used'] ?? ''}';
    return row;
  }
}

class MaterialCostCalculator extends StatefulWidget {
  const MaterialCostCalculator({super.key});
  @override
  State<MaterialCostCalculator> createState() => _MaterialCostCalculatorState();
}

class _MaterialCostCalculatorState extends State<MaterialCostCalculator> {
  final product = TextEditingController(text: 'Mini Shower Shoo');
  final packing = TextEditingController(text: '50');
  final other = TextEditingController(text: '0');
  final List<_MaterialRow> rows = [];
  Map<String, dynamic>? result;
  List<Map<String, dynamic>> saved = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    for (final entry in <(String, String)>[
      ('Bari Pin', '1'), ('Bara Pech', '1'), ('Stud', '2'),
      ('Chota Pech', '2'), ('Gutka', '2'), ('Choti Pin', '2'),
      ('Kharpech', '2'), ('Cover', '1'), ('Porcelain', '1'),
    ]) { rows.add(_MaterialRow(entry.$1, entry.$2)); }
    _loadSaved();
  }

  @override
  void dispose() {
    product.dispose(); packing.dispose(); other.dispose();
    for (final row in rows) {row.dispose();}
    super.dispose();
  }

  double _number(String v) => double.tryParse(v.trim()) ?? 0;
  String _amount(num n) => 'Rs. ${n.toStringAsFixed(2)}';
  Future<File> _saveFile() async {
    final folder = Directory('${(await getApplicationDocumentsDirectory()).path}/ShopDesk_Cost_Estimator');
    await folder.create(recursive: true);
    return File('${folder.path}/saved_estimates.json');
  }
  Future<void> _loadSaved() async {
    try {
      final file = await _saveFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is List && mounted) {
        setState(() => saved = decoded.whereType<Map>().map(
          (e) => Map<String, dynamic>.from(e)).toList());
      }
    } catch (_) { // Corrupt independent history must not interrupt ShopDesk.
      if (mounted) _notice('Unable to read previous costing history.');
    }
  }
  void _notice(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
  void _addRow() => setState(() {rows.add(_MaterialRow());result = null;});
  void _deleteRow(int i) => setState(() {
    final row = rows.removeAt(i); row.dispose(); result = null;
  });
  void _calculate() {
    final materials = <Map<String, dynamic>>[];
    for (final r in rows) {
      final name = r.name.text.trim();
      final cost = _number(r.cost.text), qty = _number(r.stock.text), use = _number(r.used.text);
      if (name.isEmpty && cost == 0 && qty == 0 && use == 0) continue;
      final grams = _number(r.gramsPerGross.text);
      if (cost < 0 || qty < 0 || use < 0 || ![cost, qty, use, grams].every((n) => n.isFinite)) {
        _notice('Costs and quantities must be valid non-negative numbers.'); return;
      }
      if (r.unit == 'Gram' && grams <= 0 && qty > 0) {
        _notice('Gram stock ke liye 1 Gross ka wazan enter karein.'); return;
      }
      final pcs = switch (r.unit) {
        'Dozen' => qty * 12,
        'Gross' => qty * 144,
        'Gram' => grams > 0 ? qty * 144 / grams : 0.0,
        _ => qty,
      };
      final each = pcs > 0 ? cost / pcs : 0.0;
      materials.add({
        'name': name.isEmpty ? 'Material ${materials.length + 1}' : name,
        'cost': cost, 'qty': qty, 'unit': r.unit,
        'grams': grams, 'stockPieces': pcs, 'used': use,
        'costPerPiece': each, 'costPerProduct': each * use,
      });
    }
    final valid = materials.where((x) => (x['stockPieces'] as double) > 0 &&
      (x['used'] as double) > 0).toList();
    if (valid.isEmpty) {
      _notice('Kam az kam 1 material ka stock aur use quantity likhein.'); return;
    }
    final packingValue = _number(packing.text);
    final otherValue = _number(other.text);
    if (packingValue < 0 || otherValue < 0 || !packingValue.isFinite || !otherValue.isFinite) {
      _notice('Packing aur other charges valid hone chahiye.'); return;
    }
    final cost = valid.fold<double>(0, (v, x) => v + (x['costPerProduct'] as double));
    final capacity = valid.map((x) => (x['stockPieces'] as double) /
      (x['used'] as double)).reduce(math.min).floor();
    final leftover = valid.fold<double>(0, (v, x) {
      final per = x['costPerPiece'] as double;
      final consumed = math.min(x['stockPieces'] as double,
        capacity * (x['used'] as double));
      return v + math.max(0, (x['cost'] as double) - per * consumed);
    });
    final dozen = cost * 12 + packingValue + otherValue;
    setState(() => result = {
      'material': cost, 'capacity': capacity, 'leftover': leftover,
      'dozen': dozen, 'piece': dozen / 12, 'rows': materials,
    });
  }
  Future<void> _save() async {
    if (result == null) { _notice('Pehle Hisaab Lagayein.'); return; }
    try {
      final data = {
        'date': DateTime.now().toIso8601String(),
        'product': product.text.trim(), 'packing': packing.text,
        'other': other.text,
        'formRows': rows.map((e) => e.toJson()).toList(),
        'result': result,
      };
      saved.insert(0, data);
      final file = await _saveFile();
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(saved));
      if (await file.exists()) await file.delete();
      await temp.rename(file.path);
      if (mounted) {setState(() {}); _notice('Costing saved separately from ShopDesk inventory.');}
    } catch (e) {_notice('Save failed: $e');}
  }
  void _restore(Map<String, dynamic> data) {
    final list = (data['formRows'] as List?) ?? [];
    for (final r in rows) {r.dispose();}
    rows.clear();
    for (final r in list) {rows.add(_MaterialRow.fromJson(Map<String, dynamic>.from(r as Map)));}
    product.text = '${data['product'] ?? ''}';
    packing.text = '${data['packing'] ?? '0'}';
    other.text = '${data['other'] ?? '0'}';
    setState(() => result = null);
  }
  String _csv(String text) => '"${text.replaceAll('"', '""')}"';
  Future<void> _exportCsv() async {
    if (result == null) {_notice('Pehle Hisaab Lagayein.'); return;}
    final out = StringBuffer();
    out.writeln('Material Cost Estimate');
    out.writeln('Product,${_csv(product.text)}');
    out.writeln('Material,Total Cost,Stock Qty,Unit,Grams per Gross,Stock Pieces,Use per Product,Used Cost');
    for (final x in (result!['rows'] as List)) {
      out.writeln([x['name'],x['cost'],x['qty'],x['unit'],x['grams'],
        x['stockPieces'],x['used'],x['costPerProduct']].map((v) => _csv('$v')).join(','));
    }
    out.writeln('Material Cost per Piece,${result!['material']}');
    out.writeln('Packing per Dozen,${packing.text}');
    out.writeln('Other Expense per Dozen,${other.text}');
    out.writeln('Final Cost per Dozen,${result!['dozen']}');
    out.writeln('Final Cost per Piece,${result!['piece']}');
    out.writeln('Maximum Production,${result!['capacity']}');
    out.writeln('Remaining Material Value,${result!['leftover']}');
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Export Material Costing CSV',
      fileName: 'material_cost_${DateTime.now().millisecondsSinceEpoch}.csv',
      type: FileType.custom, allowedExtensions: ['csv']);
    if (path != null) {await File(path).writeAsString('\uFEFF${out.toString()}'); _notice('CSV exported.');}
  }
  Widget _input(TextEditingController c, String label, {double width = 130}) =>
    SizedBox(width: width, child: TextField(controller: c,
      keyboardType: label == 'Material' || label == 'Product' ? TextInputType.text :
        const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, isDense: true,
        border: const OutlineInputBorder())));
  Widget _metric(String title, String value, IconData icon) => Container(
    width: 216, padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFD4E7F9)),
      borderRadius: BorderRadius.circular(12)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
      Icon(icon, color: const Color(0xFF2181D9)),
      const SizedBox(height: 8),Text(title, style: const TextStyle(fontSize: 12)),
      const SizedBox(height: 5),Text(value,style: const TextStyle(fontSize: 19,fontWeight:FontWeight.bold)),
    ]));
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: const Color(0xFFF4F9FF),
    body: ListView(padding: const EdgeInsets.all(22),children: [
      const Text('Material Cost Estimator', style: TextStyle(fontSize: 25,fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),const Text('Independent costing tool • no connection to sales, purchases, accounts or stock',
        style: TextStyle(color: Colors.blueGrey)),
      const SizedBox(height: 16),
      Card(child: Padding(padding: const EdgeInsets.all(15),child: Wrap(
        spacing: 14, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _input(product, 'Product', width: 250),
          _input(packing, 'Packing / Dozen'),
          _input(other, 'Other / Dozen'),
          OutlinedButton.icon(onPressed: _addRow,icon:const Icon(Icons.add),label:const Text('Add Material')),
          FilledButton.icon(onPressed: _calculate,icon:const Icon(Icons.calculate),label:const Text('Calculate')),
          OutlinedButton.icon(onPressed: _save,icon:const Icon(Icons.save_outlined),label:const Text('Save')),
          OutlinedButton.icon(onPressed: _exportCsv,icon:const Icon(Icons.file_download_outlined),label:const Text('Export CSV')),
        ]))),
      const SizedBox(height: 8),const Text('1 Dozen = 12 Pieces   •   1 Gross = 144 Pieces   •   Gram needs weight of 1 Gross',
        style: TextStyle(fontSize: 12,color: Colors.blueGrey)),
      const SizedBox(height: 12),
      for (var i = 0; i < rows.length; i++) Card(key: ObjectKey(rows[i]),child: Padding(
        padding: const EdgeInsets.all(10),child: Wrap(spacing: 9,runSpacing:9,crossAxisAlignment:WrapCrossAlignment.center,children:[
          SizedBox(width: 25,child:Text('${i+1}',style:const TextStyle(fontWeight:FontWeight.bold))),
          _input(rows[i].name,'Material',width: 185),
          _input(rows[i].cost,'Purchase Cost'),
          _input(rows[i].stock,'Stock Qty',width:100),
          SizedBox(width: 133,child: DropdownButtonFormField<String>(initialValue: rows[i].unit,
            decoration:const InputDecoration(labelText:'Stock Unit',isDense:true,border:OutlineInputBorder()),
            items:const ['Pieces','Dozen','Gross','Gram'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
            onChanged:(v)=>setState(()=>rows[i].unit=v??'Pieces'))),
          _input(rows[i].gramsPerGross,'Gram / Gross',width:120),
          _input(rows[i].used,'Use / Product',width:125),
          IconButton(tooltip:'Remove material',onPressed:()=>_deleteRow(i),icon:const Icon(Icons.delete_outline,color:Colors.red)),
        ]))),
      const SizedBox(height:16),
      if (result != null) ...[
        Wrap(spacing:10,runSpacing:10,children:[
          _metric('Material cost / piece',_amount(result!['material'] as num),Icons.construction_outlined),
          _metric('Final cost / dozen',_amount(result!['dozen'] as num),Icons.inventory_2_outlined),
          _metric('Final cost / piece',_amount(result!['piece'] as num),Icons.sell_outlined),
          _metric('Max pieces possible','${result!['capacity']} pcs',Icons.factory_outlined),
          _metric('Remaining material value',_amount(result!['leftover'] as num),Icons.account_balance_wallet_outlined),
        ]),const SizedBox(height: 12),
      ],
      ExpansionTile(title:Text('Saved Calculations (${saved.length})'),children:[
        if (saved.isEmpty)const ListTile(title:Text('No saved estimates yet.')),
        for (final e in saved.take(100)) ListTile(title:Text('${e['product']}'),
          subtitle:Text('${e['date']}'.replaceFirst('T',' ')),
          trailing:const Icon(Icons.restore),onTap:()=>_restore(e)),
      ]),
    ]));
}
