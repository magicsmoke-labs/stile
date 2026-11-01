class CsvImportPreview {
  final List<String> headers;
  final List<List<dynamic>> rows;
  final Map<String, String?> columnMapping; // csvHeader -> canonicalField

  const CsvImportPreview({
    required this.headers,
    required this.rows,
    required this.columnMapping,
  });

  CsvImportPreview copyWith({
    List<String>? headers,
    List<List<dynamic>>? rows,
    Map<String, String?>? columnMapping,
  }) {
    return CsvImportPreview(
      headers: headers ?? this.headers,
      rows: rows ?? this.rows,
      columnMapping: columnMapping ?? this.columnMapping,
    );
  }

  /// Resolve an attendee record from a data row using the column mapping.
  Map<String, dynamic> resolveRow(List<dynamic> row) {
    final mapped = <String, dynamic>{};
    final custom = <String, dynamic>{};

    for (int i = 0; i < headers.length; i++) {
      final header = headers[i];
      final value = i < row.length ? row[i]?.toString().trim() ?? '' : '';
      final canonical = columnMapping[header];

      if (canonical == null) {
        if (value.isNotEmpty) custom[header] = value;
      } else {
        mapped[canonical] = value;
      }
    }

    // Combine firstName + lastName into name if name not directly mapped
    final first = mapped['firstName'] as String? ?? '';
    final last = mapped['lastName'] as String? ?? '';
    if (!mapped.containsKey('name')) {
      final combined = '$first $last'.trim();
      if (combined.isNotEmpty) mapped['name'] = combined;
    }

    mapped['customMetadata'] = custom;
    return mapped;
  }
}
