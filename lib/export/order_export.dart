import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../formats.dart';
import '../orders.dart';

/// Formatos en los que se puede exportar un pedido.
enum OrderExportFormat {
  pdf('PDF', 'pdf', 'application/pdf'),
  png('PNG', 'png', 'image/png');

  const OrderExportFormat(this.label, this.extension, this.mimeType);

  final String label;
  final String extension;
  final String mimeType;
}

/// Genera el documento de [order] listo para enviar al proveedor, encabezado
/// con el nombre del [establishment] que lo pide.
Future<Uint8List> buildOrderFile(
  PurchaseOrder order,
  OrderExportFormat format, {
  required String establishment,
}) =>
    switch (format) {
      OrderExportFormat.pdf => _buildPdf(order, establishment),
      OrderExportFormat.png => _buildPng(order, establishment),
    };

/// «pedido-12.pdf», o con la fecha si todavía no se ha guardado.
String orderFileName(PurchaseOrder order, OrderExportFormat format) {
  final date = order.createdAt;
  String two(int value) => value.toString().padLeft(2, '0');
  final suffix = order.id?.toString() ??
      '${date.year}-${two(date.month)}-${two(date.day)}';
  return 'pedido-$suffix.${format.extension}';
}

String _dateLabel(PurchaseOrder order) {
  final date = order.confirmedAt ?? order.createdAt;
  return '${formatLongDate(date)} de ${date.year}';
}

const _columns = ['Cantidad', 'Unidad de medida', 'Producto'];

/// Las fuentes estándar de PDF solo cubren Latin-1, suficiente para español.
/// Se adapta la tipografía habitual y se sustituye el resto para no fallar.
String pdfSafeText(String text) {
  const replacements = {
    '–': '-',
    '—': '-',
    '−': '-',
    '‘': "'",
    '’': "'",
    '“': '"',
    '”': '"',
    '…': '...',
    '€': 'EUR',
    '\u202f': ' ',
  };
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(replacements[char] ?? (rune <= 0xff ? char : '?'));
  }
  return buffer.toString();
}

Future<Uint8List> _buildPdf(PurchaseOrder order, String establishment) {
  final document = pw.Document(title: pdfSafeText(order.title));
  final notes = order.notes.trim();
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Página ${context.pageNumber} de ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
      ),
      build: (_) => [
        pw.Text(
          pdfSafeText(establishment),
          style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700),
        ),
        pw.Text(
          pdfSafeText(order.title),
          style:
              const pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 8),
        pw.Text(pdfSafeText('Proveedor: ${order.supplierLabel}')),
        pw.Text(pdfSafeText('Para: ${order.floorLabel}')),
        pw.Text(pdfSafeText('Fecha: ${_dateLabel(order)}')),
        pw.SizedBox(height: 16),
        pw.TableHelper.fromTextArray(
          headers: _columns,
          data: [
            for (final line in order.lines)
              [
                '${line.quantity}',
                pdfSafeText(line.measureName),
                pdfSafeText(line.productName),
              ],
          ],
          headerStyle: const pw.TextStyle(fontWeight: pw.FontWeight.bold),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          cellPadding:
              const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          headerAlignment: pw.Alignment.centerLeft,
          cellAlignment: pw.Alignment.centerLeft,
          columnWidths: const {
            0: pw.FlexColumnWidth(1.3),
            1: pw.FlexColumnWidth(2.2),
            2: pw.FlexColumnWidth(4),
          },
        ),
        if (notes.isNotEmpty) ...[
          pw.SizedBox(height: 16),
          pw.Text('Notas',
              style: const pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.Paragraph(text: pdfSafeText(notes)),
        ],
      ],
    ),
  );
  return document.save();
}

/// Dibuja el pedido en una única imagen, tan alta como haga falta.
Future<Uint8List> _buildPng(PurchaseOrder order, String establishment) async {
  const width = 800.0;
  const margin = 40.0;
  const cellPadding = 10.0;
  const contentWidth = width - margin * 2;
  const columnX = [margin, margin + 120, margin + 330];
  const columnWidths = [120.0, 210.0, contentWidth - 330];
  const ink = Color(0xFF1C1B1F);
  const muted = Color(0xFF5F5E63);

  TextPainter text(
    String value, {
    double size = 18,
    bool bold = false,
    Color color = ink,
    double maxWidth = contentWidth,
  }) =>
      TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: size,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWidth);

  List<TextPainter> row(List<String> cells, {bool bold = false}) => [
        for (var i = 0; i < cells.length; i++)
          text(
            cells[i],
            bold: bold,
            maxWidth: columnWidths[i] - cellPadding * 2,
          ),
      ];
  double rowHeight(List<TextPainter> cells) =>
      cells.map((cell) => cell.height).reduce(math.max) + cellPadding * 2;

  final header = [
    text(establishment, color: muted),
    text(order.title, size: 32, bold: true),
    text('Proveedor: ${order.supplierLabel}'),
    text('Para: ${order.floorLabel}'),
    text('Fecha: ${_dateLabel(order)}'),
  ];
  final rows = [
    row(_columns, bold: true),
    for (final line in order.lines)
      row(['${line.quantity}', line.measureName, line.productName]),
  ];
  final notes = order.notes.trim().isEmpty
      ? const <TextPainter>[]
      : [text('Notas', bold: true), text(order.notes.trim())];

  double sum(Iterable<double> values) => values.fold(0, (a, b) => a + b);
  const gap = 20.0;
  final height = margin * 2 +
      sum(header.map((line) => line.height + 4)) +
      gap +
      sum(rows.map(rowHeight)) +
      (notes.isEmpty ? 0 : gap + sum(notes.map((line) => line.height + 4)));

  // Al doble de resolución salvo que la imagen superase el tamaño de textura
  // que admiten todos los navegadores.
  final scale = math.min(2.0, 8000 / height);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width, height),
    Paint()..color = const Color(0xFFFFFFFF),
  );

  var y = margin;
  for (final line in header) {
    line.paint(canvas, Offset(margin, y));
    y += line.height + 4;
  }
  y += gap;
  final border = Paint()
    ..color = const Color(0xFFBDBDBD)
    ..style = PaintingStyle.stroke;
  for (final (index, cells) in rows.indexed) {
    final rect = Rect.fromLTWH(margin, y, contentWidth, rowHeight(cells));
    if (index == 0) {
      canvas.drawRect(rect, Paint()..color = const Color(0xFFEEEEEE));
    }
    canvas.drawRect(rect, border);
    for (var i = 0; i < cells.length; i++) {
      cells[i].paint(canvas, Offset(columnX[i] + cellPadding, y + cellPadding));
    }
    y = rect.bottom;
  }
  if (notes.isNotEmpty) y += gap;
  for (final line in notes) {
    line.paint(canvas, Offset(margin, y));
    y += line.height + 4;
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (width * scale).round(),
    (height * scale).ceil(),
  );
  picture.dispose();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('No se pudo generar la imagen.');
    return data.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
