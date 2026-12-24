import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/utils/geo_parse.dart';
import '../../../core/widgets/otzar_dialog.dart';
import '../../../data/services/storage_service.dart';

class ExportFormatItem {
  final String id;
  final String name;
  final String desc;
  final String size;
  final int colorHex;

  const ExportFormatItem({
    required this.id,
    required this.name,
    required this.desc,
    required this.size,
    required this.colorHex,
  });
}

class ExportHubController extends GetxController {
  final StorageService _storage = Get.find<StorageService>();
  final selectedFormats = <String>['pdf', 'kml'].obs;
  final selectedDateRange = '7d'.obs;
  final isExporting = false.obs;

  static const List<ExportFormatItem> formats = [
    ExportFormatItem(
      id: 'pdf',
      name: 'PDF Field Report',
      desc: 'Complete geological summary with photos, maps & analysis',
      size: 'Generated from local logs',
      colorHex: 0xFFE65100,
    ),
    ExportFormatItem(
      id: 'kml',
      name: 'KML / Shapefile',
      desc: 'ArcGIS & Google Earth compatible geospatial export',
      size: 'Generated from local logs',
      colorHex: 0xFF00C853,
    ),
    ExportFormatItem(
      id: 'csv',
      name: 'CSV Dataset',
      desc: 'Raw tabular data for Excel, QGIS & lab analysis',
      size: 'Generated from local logs',
      colorHex: 0xFF00E5FF,
    ),
    ExportFormatItem(
      id: 'json',
      name: 'GeoJSON Export',
      desc: 'Open-standard geospatial format for web & custom GIS',
      size: 'Generated from local logs',
      colorHex: 0xFFD4AF37,
    ),
  ];

  void toggleFormat(String id) {
    HapticFeedback.selectionClick();
    if (selectedFormats.contains(id)) {
      selectedFormats.remove(id);
    } else {
      selectedFormats.add(id);
    }
  }

  void setDateRange(String range) {
    HapticFeedback.selectionClick();
    selectedDateRange.value = range;
  }

  List<Map<String, dynamic>> _filteredLogs() {
    final logs = _storage.getDiscoveryLogs();
    final now = DateTime.now();
    Duration? window;
    switch (selectedDateRange.value) {
      case '24h':
        window = const Duration(hours: 24);
        break;
      case '7d':
        window = const Duration(days: 7);
        break;
      case '30d':
        window = const Duration(days: 30);
        break;
      case 'All':
        window = null;
        break;
      default:
        window = null;
    }
    if (window == null) return logs;
    return logs.where((log) {
      final raw = log['timestamp']?.toString();
      if (raw == null || raw.isEmpty) return true;
      final parsed = DateTime.tryParse(raw);
      if (parsed == null) return true;
      return now.difference(parsed) <= window!;
    }).toList();
  }

  Future<void> exportSelected() async {
    if (selectedFormats.isEmpty || isExporting.value) return;

    HapticFeedback.heavyImpact();
    isExporting.value = true;

    try {
      final logs = _filteredLogs();
      if (logs.isEmpty) {
        OtzarDialog.show(
          title: 'Nothing to Export',
          message: 'No discovery logs match the selected date range.',
          confirmText: 'OK',
          type: OtzarDialogType.info,
        );
        return;
      }

      final docs = await getApplicationDocumentsDirectory();
      final exportDir = Directory('${docs.path}/OTZAR_Exports');
      if (!exportDir.existsSync()) {
        exportDir.createSync(recursive: true);
      }
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final written = <String>[];

      if (selectedFormats.contains('csv')) {
        final file = File('${exportDir.path}/otzar_$stamp.csv');
        await file.writeAsString(_toCsv(logs));
        written.add(file.path);
      }
      if (selectedFormats.contains('json')) {
        final file = File('${exportDir.path}/otzar_$stamp.geojson');
        await file.writeAsString(const JsonEncoder.withIndent('  ').convert(_toGeoJson(logs)));
        written.add(file.path);
      }
      if (selectedFormats.contains('kml')) {
        final file = File('${exportDir.path}/otzar_$stamp.kml');
        await file.writeAsString(_toKml(logs));
        written.add(file.path);
      }
      if (selectedFormats.contains('pdf')) {
        final file = File('${exportDir.path}/otzar_$stamp.pdf');
        await file.writeAsBytes(await _toPdf(logs));
        written.add(file.path);
      }

      OtzarDialog.show(
        title: 'Export Complete',
        message:
            'Wrote ${written.length} file(s) from ${logs.length} discovery log(s) to ${exportDir.path}.',
        confirmText: 'Done',
        type: OtzarDialogType.success,
      );
    } catch (e) {
      OtzarDialog.show(
        title: 'Export Failed',
        message: 'Could not generate export files: $e',
        confirmText: 'Close',
        type: OtzarDialogType.error,
      );
    } finally {
      isExporting.value = false;
    }
  }

  String _csvEscape(dynamic value) {
    final text = (value ?? '').toString().replaceAll('"', '""');
    return '"$text"';
  }

  String _toCsv(List<Map<String, dynamic>> logs) {
    final buffer = StringBuffer(
      'tag,name,formula,confidence,grade,lat,lon,altitude,city,country,date,notes,synced\n',
    );
    for (final log in logs) {
      buffer.writeln([
        _csvEscape(log['tag']),
        _csvEscape(log['name']),
        _csvEscape(log['formula']),
        _csvEscape(log['conf']),
        _csvEscape(log['grade']),
        _csvEscape(parseCoordinate(log['lat_decimal'] ?? log['lat'])),
        _csvEscape(parseCoordinate(log['lon_decimal'] ?? log['lon'])),
        _csvEscape(log['altitude']),
        _csvEscape(log['city']),
        _csvEscape(log['country']),
        _csvEscape(log['date']),
        _csvEscape(log['notes']),
        _csvEscape(log['synced']),
      ].join(','));
    }
    return buffer.toString();
  }

  Map<String, dynamic> _toGeoJson(List<Map<String, dynamic>> logs) {
    return {
      'type': 'FeatureCollection',
      'features': logs.map((log) {
        final lat = parseCoordinate(log['lat_decimal'] ?? log['lat']);
        final lon = parseCoordinate(log['lon_decimal'] ?? log['lon']);
        return {
          'type': 'Feature',
          'geometry': lat == null || lon == null
              ? null
              : {
                  'type': 'Point',
                  'coordinates': [lon, lat],
                },
          'properties': {
            'tag': log['tag'],
            'name': log['name'],
            'formula': log['formula'],
            'confidence': log['conf'],
            'grade': log['grade'],
            'notes': log['notes'],
            'city': log['city'],
            'country': log['country'],
            'date': log['date'],
          },
        };
      }).toList(),
    };
  }

  String _toKml(List<Map<String, dynamic>> logs) {
    final placemarks = logs.map((log) {
      final lat = parseCoordinate(log['lat_decimal'] ?? log['lat']);
      final lon = parseCoordinate(log['lon_decimal'] ?? log['lon']);
      if (lat == null || lon == null) return '';
      final name = (log['name'] ?? 'Specimen').toString();
      final tag = (log['tag'] ?? '').toString();
      return '''
    <Placemark>
      <name>$name $tag</name>
      <description>${log['notes'] ?? ''}</description>
      <Point><coordinates>$lon,$lat,0</coordinates></Point>
    </Placemark>''';
    }).join('\n');

    return '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <name>OTZAR Discoveries</name>
$placemarks
  </Document>
</kml>
''';
  }

  Future<List<int>> _toPdf(List<Map<String, dynamic>> logs) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        build: (context) => [
          pw.Header(level: 0, child: pw.Text('OTZAR Field Report')),
          pw.Text('Generated ${DateTime.now().toIso8601String()}'),
          pw.SizedBox(height: 12),
          pw.Text('Discoveries: ${logs.length}'),
          pw.SizedBox(height: 12),
          ...logs.map((log) {
            final lat = parseCoordinate(log['lat_decimal'] ?? log['lat']);
            final lon = parseCoordinate(log['lon_decimal'] ?? log['lon']);
            return pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('${log['name'] ?? 'Specimen'}  ${log['tag'] ?? ''}'),
                  pw.Text('Formula: ${log['formula'] ?? 'N/A'}'),
                  pw.Text('Confidence: ${log['conf'] ?? 'N/A'}'),
                  pw.Text('Location: ${lat ?? 'N/A'}, ${lon ?? 'N/A'}'),
                  pw.Text('Notes: ${log['notes'] ?? ''}'),
                ],
              ),
            );
          }),
        ],
      ),
    );
    return doc.save();
  }
}
