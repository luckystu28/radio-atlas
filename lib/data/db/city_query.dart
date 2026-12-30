/// Parses free-text location queries such as "Lancaster, PA" or
/// "Lancaster, Pennsylvania" into a cleaned city/search query and state code.
class CityStateQuery {
  const CityStateQuery({required this.queryText, this.stateCode});

  final String queryText;
  final String? stateCode;
}

class CityQueryParser {
  static const Map<String, String> stateNamesToCodes = {
    'alabama': 'AL',
    'alaska': 'AK',
    'arizona': 'AZ',
    'arkansas': 'AR',
    'california': 'CA',
    'colorado': 'CO',
    'connecticut': 'CT',
    'delaware': 'DE',
    'district of columbia': 'DC',
    'florida': 'FL',
    'georgia': 'GA',
    'hawaii': 'HI',
    'idaho': 'ID',
    'illinois': 'IL',
    'indiana': 'IN',
    'iowa': 'IA',
    'kansas': 'KS',
    'kentucky': 'KY',
    'louisiana': 'LA',
    'maine': 'ME',
    'maryland': 'MD',
    'massachusetts': 'MA',
    'michigan': 'MI',
    'minnesota': 'MN',
    'mississippi': 'MS',
    'missouri': 'MO',
    'montana': 'MT',
    'nebraska': 'NE',
    'nevada': 'NV',
    'new hampshire': 'NH',
    'new jersey': 'NJ',
    'new mexico': 'NM',
    'new york': 'NY',
    'north carolina': 'NC',
    'north dakota': 'ND',
    'ohio': 'OH',
    'oklahoma': 'OK',
    'oregon': 'OR',
    'pennsylvania': 'PA',
    'puerto rico': 'PR',
    'rhode island': 'RI',
    'south carolina': 'SC',
    'south dakota': 'SD',
    'tennessee': 'TN',
    'texas': 'TX',
    'utah': 'UT',
    'vermont': 'VT',
    'virginia': 'VA',
    'washington': 'WA',
    'west virginia': 'WV',
    'wisconsin': 'WI',
    'wyoming': 'WY',
  };

  static final Set<String> stateCodes = stateNamesToCodes.values.toSet();

  /// Resolves a 2-letter code or full state name to its uppercase 2-letter code.
  static String? resolveState(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[^a-zA-Z\s]'), '').trim();
    if (cleaned.isEmpty) return null;
    final upper = cleaned.toUpperCase();
    if (upper.length == 2 && stateCodes.contains(upper)) {
      return upper;
    }
    return stateNamesToCodes[cleaned.toLowerCase()];
  }

  /// Parses "Lancaster, PA", "Lancaster, Pennsylvania", or bare "Lancaster".
  static CityStateQuery parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const CityStateQuery(queryText: '');

    final commaIndex = trimmed.lastIndexOf(',');
    if (commaIndex > 0 && commaIndex < trimmed.length - 1) {
      final left = trimmed.substring(0, commaIndex).trim();
      final right = trimmed.substring(commaIndex + 1).trim();
      final code = resolveState(right);
      if (code != null && left.isNotEmpty) {
        return CityStateQuery(queryText: left, stateCode: code);
      }
    }
    return CityStateQuery(queryText: trimmed);
  }

  /// Tokenizes [raw] into safe FTS5 prefix tokens, stripping punctuation like
  /// commas so "Lancaster, PA" or "St. Louis" never breaks FTS5 syntax.
  static String toFtsMatch(String raw) {
    final tokens = raw
        .trim()
        .replaceAll(RegExp(r'[,;:()\[\]{}"]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => '"${t.replaceAll('"', '')}"*')
        .join(' ');
    return tokens.isEmpty ? '"${raw.trim().replaceAll('"', '')}"*' : tokens;
  }
}
