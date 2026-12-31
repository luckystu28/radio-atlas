import 'dart:convert';
import 'dart:io';

import '../models/frequency_record.dart';
import 'app_database.dart';

/// A small snapshot of favorites that Android can back up independently of
/// the much larger catalog database.
class FavoritesBackup {
  static const fileName = 'radio_atlas_favorites.json';
  static const maxBytes = 10 * 1024 * 1024;

  static bool initialize(AppDatabase db, File file, {required bool freshDb}) {
    if (freshDb && file.existsSync()) {
      try {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is! List) {
          throw const FormatException('Invalid favorites backup');
        }
        final records = <FrequencyRecord>[
          for (final raw in decoded)
            if (raw is Map)
              FrequencyRecord.fromJson(Map<String, dynamic>.from(raw)),
        ];
        db.setLoadedStates(db.loadedStates());
        final restore = <FrequencyRecord>[];
        for (final record in records) {
          final matches = db.raw.select(
            'SELECT id FROM frequencies WHERE state_code = ? '
            'AND frequency_hz = ? AND callsign IS ? AND county_fips IS ? '
            'AND licensee IS ? LIMIT 1',
            [
              record.stateCode,
              record.frequencyHz,
              record.callsign,
              record.countyFips,
              record.licensee,
            ],
          );
          if (matches.isNotEmpty) {
            db.setFavorite(matches.first['id'] as int, true);
          } else {
            // Keep restored favorites when first-launch setup installs states.
            restore.add(
              record.copyWith(
                isFavorite: true,
                packId: 'restored-favorite',
                source: record.source == 'builtin-sample'
                    ? 'restored'
                    : record.source,
              ),
            );
          }
        }
        db.insertFrequencies(restore);
      } catch (_) {
        // Leave an unreadable backup untouched rather than losing its contents.
        return false;
      }
    }
    save(db, file);
    return true;
  }

  static void save(AppDatabase db, File file) {
    try {
      final rows = db.raw.select(
        'SELECT * FROM frequencies WHERE is_favorite = 1 ORDER BY id',
      );
      final content = jsonEncode([
        for (final row in rows)
          (FrequencyRecord.fromRow(row).toJson()..remove('id')),
      ]);
      if (utf8.encode(content).length > maxBytes) return;
      if (file.existsSync() && file.readAsStringSync() == content) return;
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(content, flush: true);
      temp.renameSync(file.path);
    } catch (_) {
      // A backup snapshot failure must not interrupt use of the app.
    }
  }
}
