import 'dart:io';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:stile/core/utils/fuzzy_matcher.dart';
import 'package:stile/models/csv_import_model.dart';

class CsvService {
  CsvService._();
  static final CsvService instance = CsvService._();

  /// Opens file picker and parses the selected CSV.
  Future<CsvImportPreview?> pickAndParse() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );

    if (result == null || result.files.isEmpty) return null;

    final file = result.files.first;
    String content;

    if (file.bytes != null) {
      content = String.fromCharCodes(file.bytes!);
    } else if (file.path != null) {
      content = await File(file.path!).readAsString();
    } else {
      return null;
    }

    return _parse(content);
  }

  CsvImportPreview _parse(String content) {
    // Normalize line endings
    final normalized = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    final rows = const CsvToListConverter(
      eol: '\n',
      shouldParseNumbers: false,
    ).convert(normalized);

    if (rows.isEmpty) {
      return const CsvImportPreview(
        headers: [],
        rows: [],
        columnMapping: {},
      );
    }

    final headers = rows.first.map((h) => h.toString().trim()).toList();
    final dataRows = rows
        .skip(1)
        .where((r) => r.any((c) => c.toString().trim().isNotEmpty))
        .toList();
    final mapping = FuzzyMatcher.autoMap(headers);

    return CsvImportPreview(
      headers: headers,
      rows: dataRows,
      columnMapping: mapping,
    );
  }
}
