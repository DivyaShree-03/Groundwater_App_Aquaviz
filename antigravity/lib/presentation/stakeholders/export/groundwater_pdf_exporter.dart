import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../data/models/nwdp_models.dart';
import '../../../domain/entities/kerala_block.dart';
import 'pdf_saver_stub.dart'
    if (dart.library.js_interop) 'pdf_saver_web.dart'
    if (dart.library.io) 'pdf_saver_io.dart';

String _pdfSafe(String text) {
  return text
      .replaceAll('\u2014', '-')
      .replaceAll('\u2013', '-')
      .replaceAll('\u00B2', '2')
      .replaceAll('\u00B3', '3')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
}

/// Builds a multi-section PDF report containing scope metadata, combined
/// forecasting performance, block assessment summary, and NWDP station readings.
Future<Uint8List> buildGroundwaterReportPdfBytes({
  required String state,
  String? district,
  required String horizonLabel,
  required List<KeralaBlock> blocks,
  required List<NwdpReading> readings,
}) async {
  final doc = pw.Document();
  final safeState = _pdfSafe(state);
  final safeDistrict = district != null ? _pdfSafe(district) : null;
  final scopeLabel = safeDistrict != null && safeDistrict.trim().isNotEmpty
      ? '$safeDistrict, $safeState'
      : safeState;
  final generatedAt = DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now());

  final blockRows = blocks.take(60).map((b) {
    return [
      _pdfSafe(b.code),
      _pdfSafe(b.displayName),
      _pdfSafe(b.displayDistrict),
      _pdfSafe(b.normalizedCategory),
      _pdfSafe(b.aquifer.isEmpty ? '-' : b.aquifer),
    ];
  }).toList();

  final readingRows = readings.take(60).map((r) {
    final gwl = r.latest?.gwl;
    final prev = r.previous?.gwl;
    final delta = r.changeVsPrevious;
    return [
      _pdfSafe(r.station.isEmpty ? r.id : r.station),
      _pdfSafe(r.district.isEmpty ? '-' : r.district),
      _pdfSafe(r.state.isEmpty ? '-' : r.state),
      gwl != null ? '${gwl.toStringAsFixed(2)} m' : '-',
      prev != null ? '${prev.toStringAsFixed(2)} m' : '-',
      delta != null
          ? '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(2)} m'
          : '-',
      _pdfSafe(
        r.latest?.rawTimestamp.isNotEmpty == true
            ? r.latest!.rawTimestamp
            : '-',
      ),
    ];
  }).toList();

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (context) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromHex('#1E3A8A'),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'AquaViz Groundwater Intelligence Report',
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Scope: $scopeLabel  |  Horizon: ${_pdfSafe(horizonLabel)}  |  Generated: $generatedAt',
                style: const pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Text(
          'Combined Forecasting Performance',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 6),
        pw.Row(
          children: [
            pw.Expanded(
              child: pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius:
                      const pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '0.858',
                      style: pw.TextStyle(
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#10B981'),
                      ),
                    ),
                    pw.Text(
                      'Average R2',
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius:
                      const pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '0.1345 m',
                      style: pw.TextStyle(
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#10B981'),
                      ),
                    ),
                    pw.Text(
                      'Average MAE',
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          'NWDP Station Readings (${readings.length} total${readings.length > 60 ? ', showing first 60' : ''})',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 6),
        if (readingRows.isEmpty)
          pw.Text(
            'No NWDP station readings available for the current filter.',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          )
        else
          pw.TableHelper.fromTextArray(
            headers: const [
              'Station',
              'District',
              'State',
              'Latest GWL',
              'Previous GWL',
              'Delta',
              'Observed At',
            ],
            data: readingRows,
            headerStyle: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#1E3A8A'),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 4,
            ),
          ),
        if (blockRows.isNotEmpty) ...[
          pw.SizedBox(height: 16),
          pw.Text(
            'Kerala Assessment Blocks (${blocks.length} total${blocks.length > 60 ? ', showing first 60' : ''})',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: const ['Code', 'Block', 'District', 'Category', 'Aquifer'],
            data: blockRows,
            headerStyle: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#1E3A8A'),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 4,
            ),
          ),
        ],
      ],
    ),
  );

  return doc.save();
}

/// Generates and downloads/saves the PDF groundwater report.
Future<String> exportGroundwaterReportPdf({
  required String state,
  String? district,
  required String horizonLabel,
  required List<KeralaBlock> blocks,
  required List<NwdpReading> readings,
}) async {
  final bytes = await buildGroundwaterReportPdfBytes(
    state: state,
    district: district,
    horizonLabel: horizonLabel,
    blocks: blocks,
    readings: readings,
  );
  final rawScope = (district != null && district.trim().isNotEmpty)
      ? '${state}_$district'
      : state;
  final safeScope = rawScope
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
  final fileName =
      'aquaviz_report_${safeScope.isEmpty ? 'report' : safeScope}_$stamp.pdf';
  return savePdfBytes(bytes, fileName);
}
