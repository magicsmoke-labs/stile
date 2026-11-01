/// Formats raw NFC UID bytes to a canonical uppercase hex string.
class UidFormatter {
  UidFormatter._();

  /// Converts a raw UID string (may contain colons or spaces) to
  /// uppercase hex without separators.
  static String normalize(String raw) {
    return raw.replaceAll(RegExp(r'[^A-Fa-f0-9]'), '').toUpperCase();
  }

  /// Formats a normalized UID with colon separators for display.
  static String display(String normalized) {
    final clean = normalize(normalized);
    final buffer = StringBuffer();
    for (int i = 0; i < clean.length; i += 2) {
      if (buffer.isNotEmpty) buffer.write(':');
      buffer.write(clean.substring(i, (i + 2).clamp(0, clean.length)));
    }
    return buffer.toString();
  }
}
