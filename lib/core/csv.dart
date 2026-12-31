/// Minimal RFC 4180 CSV reader/writer used by importers and preset exporters.
class CsvCodecUtil {
  static String encode(
    List<List<Object?>> rows, {
    bool quoteHeader = false,
    Set<String> textColumns = const {},
  }) {
    final buffer = StringBuffer();
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      for (var c = 0; c < row.length; c++) {
        if (c > 0) buffer.write(',');
        var raw = row[c]?.toString() ?? '';
        if (i > 0 &&
            c < rows.first.length &&
            textColumns.contains(rows.first[c]) &&
            raw.isNotEmpty &&
            const {61, 43, 45, 64, 9, 13}.contains(raw.codeUnitAt(0))) {
          raw = "'$raw";
        }
        final mustQuote = (i == 0 && quoteHeader) ||
            raw.contains(',') ||
            raw.contains('"') ||
            raw.contains('\n') ||
            raw.contains('\r');
        if (mustQuote) {
          buffer.write('"');
          buffer.write(raw.replaceAll('"', '""'));
          buffer.write('"');
        } else {
          buffer.write(raw);
        }
      }
      buffer.write('\n');
    }
    return buffer.toString();
  }

  static List<List<String>> decode(String input, {String? delimiter}) {
    final text = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final delim = delimiter ?? _detectDelimiter(text);
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
        continue;
      }
      if (ch == '"') {
        inQuotes = true;
      } else if (ch == delim) {
        row.add(field.toString());
        field.clear();
      } else if (ch == '\n') {
        row.add(field.toString());
        field.clear();
        if (row.any((value) => value.trim().isNotEmpty)) {
          rows.add(row);
        }
        row = <String>[];
      } else {
        field.write(ch);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      if (row.any((value) => value.trim().isNotEmpty)) {
        rows.add(row);
      }
    }
    return rows;
  }

  static String _detectDelimiter(String text) {
    final first = text.split('\n').first;
    final counts = {
      ',': ','.allMatches(first).length,
      '|': '|'.allMatches(first).length,
      '\t': '\t'.allMatches(first).length,
      ';': ';'.allMatches(first).length,
    };
    return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }
}
