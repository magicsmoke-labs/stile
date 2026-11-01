/// Fuzzy column header matcher for CSV ingestion.
/// Returns a confidence score 0.0–1.0 for how well a CSV header
/// matches a canonical field name.
class FuzzyMatcher {
  FuzzyMatcher._();

  /// Known aliases for each canonical field.
  static const Map<String, List<String>> _aliases = {
    'name': [
      'name', 'full name', 'fullname', 'full_name', 'attendee name',
      'attendee', 'participant', 'guest name', 'guest',
    ],
    'firstName': [
      'first name', 'firstname', 'first_name', 'given name', 'forename',
    ],
    'lastName': [
      'last name', 'lastname', 'last_name', 'surname', 'family name',
    ],
    'email': [
      'email', 'e-mail', 'email address', 'emailaddress', 'mail',
      'contact email', 'email_address',
    ],
    'tier': [
      'tier', 'ticket type', 'ticket_type', 'tickettype', 'type',
      'category', 'pass type', 'pass', 'ticket tier', 'access level',
      'level', 'badge type',
    ],
    'ticketId': [
      'ticket id', 'ticket_id', 'ticketid', 'ticket #', 'ticket number',
      'ticket code', 'barcode', 'order id', 'order #', 'order number',
    ],
    'id': [
      'id', 'attendee id', 'attendee_id', 'attendeeid', 'uid', 'user id', 'user_id',
    ],
  };

  /// Returns the best canonical field match for [header] with its score.
  /// Returns null if no match exceeds [threshold].
  static ({String field, double score})? bestMatch(
    String header, {
    double threshold = 0.6,
  }) {
    final normalized = header.trim().toLowerCase();
    String? bestField;
    double bestScore = 0.0;

    for (final entry in _aliases.entries) {
      for (final alias in entry.value) {
        final score = _similarity(normalized, alias);
        if (score > bestScore) {
          bestScore = score;
          bestField = entry.key;
        }
      }
    }

    if (bestField != null && bestScore >= threshold) {
      return (field: bestField, score: bestScore);
    }
    return null;
  }

  /// Jaro-Winkler similarity between two strings.
  static double _similarity(String a, String b) {
    if (a == b) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;

    // Jaro
    final matchDist = (([a.length, b.length].reduce((x, y) => x > y ? x : y) ~/ 2) - 1).clamp(0, 999);
    final aMatches = List<bool>.filled(a.length, false);
    final bMatches = List<bool>.filled(b.length, false);
    int matches = 0;
    int transpositions = 0;

    for (int i = 0; i < a.length; i++) {
      final start = (i - matchDist).clamp(0, b.length - 1);
      final end = (i + matchDist + 1).clamp(0, b.length);
      for (int j = start; j < end; j++) {
        if (bMatches[j] || a[i] != b[j]) continue;
        aMatches[i] = true;
        bMatches[j] = true;
        matches++;
        break;
      }
    }

    if (matches == 0) return 0.0;

    int k = 0;
    for (int i = 0; i < a.length; i++) {
      if (!aMatches[i]) continue;
      while (!bMatches[k]) {
        k++;
      }
      if (a[i] != b[k]) transpositions++;
      k++;
    }

    final jaro = ((matches / a.length) +
            (matches / b.length) +
            ((matches - transpositions / 2) / matches)) /
        3;

    // Winkler prefix boost
    int prefix = 0;
    for (int i = 0; i < [a.length, b.length, 4].reduce((x, y) => x < y ? x : y); i++) {
      if (a[i] == b[i]) {
        prefix++;
      } else {
        break;
      }
    }

    return jaro + prefix * 0.1 * (1 - jaro);
  }

  /// Auto-map a list of CSV headers to canonical fields.
  /// Returns a map of [csvHeader] → canonical field name (or null if unmapped).
  static Map<String, String?> autoMap(List<String> headers) {
    final result = <String, String?>{};
    final usedFields = <String>{};

    // Sort by score descending to assign best matches first
    final candidates = <({String header, String field, double score})>[];
    for (final header in headers) {
      final match = bestMatch(header);
      if (match != null && !usedFields.contains(match.field)) {
        candidates.add((header: header, field: match.field, score: match.score));
      }
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));

    for (final c in candidates) {
      if (!usedFields.contains(c.field)) {
        result[c.header] = c.field;
        usedFields.add(c.field);
      }
    }

    // Remaining headers are unmapped
    for (final header in headers) {
      result.putIfAbsent(header, () => null);
    }

    return result;
  }
}
