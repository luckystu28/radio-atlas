import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:sqlite3/sqlite3.dart';

import '../../core/geo/geo_math.dart';
import '../../core/rf/propagation.dart';
import '../../core/rf/receiver_profile.dart';
import '../../core/rf/repeater_info.dart';
import '../catalog/bundled_catalog.dart';
import '../models/frequency_record.dart';
import '../models/pack_info.dart';
import '../models/query_filter.dart';
import 'city_query.dart';
import 'schema.dart';

class AppDatabase {
  AppDatabase._(this._db, {this.path});

  final Database _db;
  final String? path;

  Database get raw => _db;

  static AppDatabase openFile(String path) {
    final db = sqlite3.open(path);
    final app = AppDatabase._(db, path: path);
    app._configure();
    app._migrate();
    return app;
  }

  static AppDatabase memory() {
    final db = sqlite3.openInMemory();
    final app = AppDatabase._(db);
    app._configure();
    app._migrate();
    return app;
  }

  static int mmapSizeForPointerSize(int pointerSize) =>
      pointerSize == 4 ? 32 * 1024 * 1024 : 256 * 1024 * 1024;

  void _configure() {
    _db.execute('PRAGMA journal_mode=WAL;');
    _db.execute('PRAGMA synchronous=NORMAL;');
    _db.execute('PRAGMA temp_store=MEMORY;');
    _db.execute('PRAGMA cache_size=-32000;');
    // Limit memory mapping on 32-bit ABIs, which have a smaller address space.
    final mmapSize = mmapSizeForPointerSize(sizeOf<IntPtr>());
    _db.execute('PRAGMA mmap_size=$mmapSize;');
    _db.execute('PRAGMA foreign_keys=ON;');
    _db.execute('PRAGMA busy_timeout=5000;');
  }

  void _migrate() {
    for (final sql in RadioSchema.createStatements) {
      _db.execute(sql);
    }
    // A load that was cut short leaves the search tables missing; the seeder
    // starts over, so only build them here when no load is pending.
    if (getMeta('bulk_loading') != '1') {
      if (getMeta('schema_version') == '1') {
        _runAll(RadioSchema.dropDerived);
        _buildDerived();
      } else {
        _runAll(RadioSchema.createIndexes);
        _runAll(RadioSchema.createSearch);
        _runAll(RadioSchema.createTriggers);
      }
    }
    setMeta('schema_version', '${RadioSchema.version}');
  }

  void _runAll(List<String> statements) {
    for (final sql in statements) {
      _db.execute(sql);
    }
  }

  void _buildDerived({void Function(double fraction, String label)? onStep}) {
    onStep?.call(0, 'Building indexes');
    for (var i = 0; i < RadioSchema.createIndexes.length; i++) {
      _db.execute(RadioSchema.createIndexes[i]);
      onStep?.call(0.1 * (i + 1), 'Building indexes');
    }
    _runAll(RadioSchema.createSearch);
    onStep?.call(0.55, 'Building the map index');
    _db.execute('''
      INSERT INTO freq_rtree(id, min_lat, max_lat, min_lon, max_lon)
      SELECT id, latitude, latitude, longitude, longitude FROM frequencies
      WHERE latitude IS NOT NULL AND longitude IS NOT NULL
    ''');
    onStep?.call(0.75, 'Building search');
    _db.execute("INSERT INTO freq_fts(freq_fts) VALUES('rebuild')");
    _runAll(RadioSchema.createTriggers);
    onStep?.call(1, 'Finishing');
  }

  /// Clears old catalog rows and drops indexes. Imported rows stay.
  void beginBulkLoad() {
    setMeta('bulk_loading', '1');
    _runAll(RadioSchema.dropDerived);
    _db.execute(
      'CREATE TABLE IF NOT EXISTS kept_favorites(callsign TEXT, hz REAL, fips TEXT)',
    );
    _db.execute('''
      INSERT INTO kept_favorites
      SELECT callsign, frequency_hz, county_fips FROM frequencies
      WHERE is_favorite = 1 AND $_catalogRows
    ''');
    _db.execute('DELETE FROM frequencies WHERE $_catalogRows');
    _db.execute('DELETE FROM packs');
    _db.execute('DELETE FROM download_jobs');
  }

  static const _catalogRows =
      "(source = 'builtin-sample' OR pack_id LIKE 'state-%' "
      "OR pack_id GLOB '[A-Z][A-Z]-[0-9][0-9][0-9][0-9][0-9]')";

  int bulkInsert(
    void Function(void Function(FrequencyRecord record) emit) produce,
  ) {
    final stmt = _db.prepare(_insertSql);
    var n = 0;
    _db.execute('BEGIN IMMEDIATE');
    try {
      produce((r) {
        stmt.execute(_values(r));
        n++;
      });
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    } finally {
      stmt.close();
    }
    return n;
  }

  void endBulkLoad({void Function(double fraction, String label)? onStep}) {
    _buildDerived(onStep: onStep);
    _db.execute('''
      UPDATE frequencies SET is_favorite = 1 WHERE id IN (
        SELECT f.id FROM kept_favorites k JOIN frequencies f
        ON f.county_fips = k.fips AND f.frequency_hz = k.hz AND f.callsign IS k.callsign)
    ''');
    _db.execute('DROP TABLE kept_favorites');
    setMeta('bulk_loading', '0');
    _db.execute('ANALYZE');
    _db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    final count = frequencyCount();
    if (count > 0) {
      setMeta('bytes_per_record', '${databaseFileBytes() ~/ count}');
    }
  }

  /// Average on-disk cost of one channel, measured after the last full load.
  int get bytesPerRecord =>
      int.tryParse(getMeta('bytes_per_record') ?? '') ?? 350;

  void markCatalogInstalled(CatalogIndex index, {List<String>? onlyStates}) {
    final now = DateTime.now().toUtc();
    final size = bytesPerRecord;
    _db.execute('BEGIN IMMEDIATE');
    for (final county in index.counties) {
      if (onlyStates != null && !onlyStates.contains(county.stateCode)) {
        continue;
      }
      upsertPack(
        PackInfo(
          packId: county.packId,
          stateCode: county.stateCode,
          stateName: county.stateCode,
          countyFips: county.countyFips,
          countyName: county.name,
          version: index.version,
          recordCount: county.recordCount,
          actualBytes: county.recordCount * size,
          status: PackStatus.installed,
          progress: 1,
          updatedAt: now,
        ),
      );
    }
    _db.execute('COMMIT');
  }

  String? journalMode() {
    final rows = _db.select('PRAGMA journal_mode;');
    if (rows.isEmpty) return null;
    return rows.first.values.first?.toString();
  }

  void close() => _db.close();

  void setMeta(String key, String value) {
    _db.execute(
      'INSERT INTO meta(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
      [key, value],
    );
  }

  String? getMeta(String key) {
    final rows = _db.select('SELECT value FROM meta WHERE key = ?', [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  static const loadedStatesMetaKey = 'loaded_states';

  /// Sorted list of state codes currently loaded on this device (excluding US).
  /// On upgraded installs that predate [loadedStatesMetaKey], infers them from
  /// existing catalog rows and persists the result.
  List<String> loadedStates() {
    final raw = getMeta(loadedStatesMetaKey);
    if (raw != null) {
      if (raw.trim().isEmpty) return const [];
      return raw
          .split(',')
          .map((s) => s.trim().toUpperCase())
          .where((s) => isValidStateCode(s) && s != 'US')
          .toSet()
          .toList()
        ..sort();
    }
    final inferred = _db
        .select(
          "SELECT DISTINCT state_code FROM frequencies WHERE state_code IS NOT NULL AND state_code != '' AND state_code != 'US' ORDER BY state_code",
        )
        .map((r) => (r['state_code'] as String).toUpperCase())
        .where(isValidStateCode)
        .toList();
    if (inferred.isNotEmpty) {
      setLoadedStates(inferred);
    }
    return inferred;
  }

  void setLoadedStates(Iterable<String> codes) {
    final sorted =
        codes
            .map((s) => s.trim().toUpperCase())
            .where((s) => isValidStateCode(s) && s != 'US')
            .toSet()
            .toList()
          ..sort();
    setMeta(loadedStatesMetaKey, sorted.join(','));
  }

  int favoriteCountInState(String stateCode) {
    final rows = _db.select(
      'SELECT COUNT(*) AS n FROM frequencies WHERE state_code = ? AND is_favorite = 1',
      [stateCode.toUpperCase()],
    );
    return rows.isEmpty ? 0 : (rows.first['n'] as int);
  }

  static const _insertSql = '''
      INSERT INTO frequencies (
        frequency_hz, input_frequency_hz, offset_hz, mode, tone, dpl, nac, color_code,
        callsign, licensee, agency, service_type, state_code, county_name, county_fips,
        latitude, longitude, erp_watts, haat_meters, source, pack_id, notes, city, is_favorite
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''';

  static List<Object?> _values(FrequencyRecord r) => [
    r.frequencyHz,
    r.inputFrequencyHz,
    r.offsetHz,
    r.mode,
    r.tone,
    r.dpl,
    r.nac,
    r.colorCode,
    r.callsign,
    r.licensee,
    r.agency,
    r.serviceType,
    r.stateCode,
    r.countyName,
    r.countyFips,
    r.latitude,
    r.longitude,
    r.erpWatts,
    r.haatMeters,
    r.source,
    r.packId,
    r.notes,
    r.city,
    r.isFavorite ? 1 : 0,
  ];

  int insertFrequencies(List<FrequencyRecord> records, {int batchSize = 500}) {
    if (records.isEmpty) return 0;
    var inserted = 0;
    final stmt = _db.prepare(_insertSql);
    try {
      for (var i = 0; i < records.length; i += batchSize) {
        final end = (i + batchSize < records.length)
            ? i + batchSize
            : records.length;
        _db.execute('BEGIN IMMEDIATE');
        try {
          for (var j = i; j < end; j++) {
            final r = records[j];
            stmt.execute(_values(r));
            inserted++;
          }
          _db.execute('COMMIT');
        } catch (_) {
          _db.execute('ROLLBACK');
          rethrow;
        }
      }
    } finally {
      stmt.close();
    }
    return inserted;
  }

  FrequencyRecord? byId(int id) {
    final rows = _db.select('SELECT * FROM frequencies WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    return FrequencyRecord.fromRow(rows.first);
  }

  void setFavorite(int id, bool favorite) {
    _db.execute('UPDATE frequencies SET is_favorite = ? WHERE id = ?', [
      favorite ? 1 : 0,
      id,
    ]);
  }

  int count([FrequencyQuery query = const FrequencyQuery()]) {
    final built = _buildWhere(query);
    final rows = _db.select(
      'SELECT COUNT(*) AS n FROM frequencies f ${built.join} WHERE ${built.where}',
      built.args,
    );
    return rows.first['n'] as int;
  }

  PageResult<FrequencyRecord> query(FrequencyQuery query) {
    if (query.receivableOnly && query.origin != null) return _receivable(query);
    final built = _buildWhere(query);
    // Lists open on VHF and up; beacons and AM broadcast follow at the end.
    final order = switch (query.orderBy) {
      FrequencyOrder.frequency =>
        '(f.frequency_hz < 30000000), f.frequency_hz, f.id',
      FrequencyOrder.service => 'f.service_type ASC, f.frequency_hz ASC',
      FrequencyOrder.name => 'COALESCE(f.callsign, f.agency, f.licensee) ASC',
      FrequencyOrder.distance => 'f.frequency_hz ASC, f.id ASC',
    };
    final args = [...built.args];
    var sql =
        '''
      SELECT f.* FROM frequencies f
      ${built.join}
      WHERE ${built.where}
    ''';
    if (query.afterId != null) {
      sql += ' AND f.id > ?';
      args.add(query.afterId);
    }
    sql += ' ORDER BY $order LIMIT ? OFFSET ?';
    args.addAll([query.limit, query.offset]);
    final rows = _db.select(sql, args);
    var items = rows.map(FrequencyRecord.fromRow).toList();
    if (query.origin != null && query.orderBy == FrequencyOrder.distance) {
      items = _applyGeoFilters(items, query);
    }
    return PageResult(
      items: items,
      total: count(query),
      limit: query.limit,
      offset: query.offset,
    );
  }

  /// Everything within about 160 km is tested against the range model.
  PageResult<FrequencyRecord> _receivable(FrequencyQuery query) {
    final origin = query.origin!;
    const latPad = 1.45;
    final lonPad =
        latPad / math.max(0.2, math.cos(GeoMath.toRadians(origin.latitude)));
    final near = spatial(
      GeoBounds(
        minLat: origin.latitude - latPad,
        maxLat: origin.latitude + latPad,
        minLon: origin.longitude - lonPad,
        maxLon: origin.longitude + lonPad,
      ),
      filter: query.copyWith(receivableOnly: false),
      limit: 40000,
    );
    final hits = _applyGeoFilters(near, query);
    if (query.orderBy != FrequencyOrder.distance) {
      hits.sort((a, b) => a.frequencyHz.compareTo(b.frequencyHz));
    }
    return PageResult(
      items: hits.skip(query.offset).take(query.limit).toList(),
      total: hits.length,
      limit: query.limit,
      offset: query.offset,
    );
  }

  List<FrequencyRecord> queryAll(FrequencyQuery query) {
    // Presets ask for a specific cap; plain calls get a generous one.
    final limit = query.limit > 50 ? query.limit : 20000;
    return this.query(query.copyWith(limit: limit, offset: 0)).items;
  }

  List<FrequencyRecord> spatial(
    GeoBounds bounds, {
    FrequencyQuery filter = const FrequencyQuery(),
    int limit = 500,
  }) {
    final built = _buildWhere(filter.copyWith(bounds: bounds));
    final rows = _db.select(
      '''
      SELECT f.* FROM frequencies f
      ${built.join}
      WHERE ${built.where}
      LIMIT ?
      ''',
      [...built.args, limit],
    );
    return rows.map(FrequencyRecord.fromRow).toList();
  }

  List<FrequencyRecord> _applyGeoFilters(
    List<FrequencyRecord> items,
    FrequencyQuery query,
  ) {
    final origin = query.origin;
    if (origin == null) return items;
    final receiver = ReceiverProfile.handheld;
    const terrain = TerrainPreset.suburban;
    final filtered = <FrequencyRecord>[];
    for (final item in items) {
      if (!item.hasLocation) continue;
      // The range model covers VHF and up, not AM broadcast ground wave.
      if (query.receivableOnly && item.frequencyHz < 30e6) continue;
      final dist = GeoMath.distanceKm(
        origin,
        GeoPoint(item.latitude!, item.longitude!),
      );
      if (query.maxDistanceKm != null && dist > query.maxDistanceKm!) continue;
      if (query.receivableOnly) {
        final ranges = RfPropagation.estimateRanges(
          frequencyHz: item.frequencyHz,
          erpWatts: item.effectiveErpWatts,
          haatMeters: item.effectiveHaat,
          receiver: receiver,
          terrain: terrain,
          isRepeater: RepeaterInfo.isRepeater(item),
        );
        if (dist > ranges.fringeKm) continue;
      }
      filtered.add(item);
    }
    if (query.orderBy == FrequencyOrder.distance) {
      filtered.sort((a, b) {
        final da = GeoMath.distanceKm(
          origin,
          GeoPoint(a.latitude!, a.longitude!),
        );
        final db = GeoMath.distanceKm(
          origin,
          GeoPoint(b.latitude!, b.longitude!),
        );
        return da.compareTo(db);
      });
    }
    return filtered;
  }

  final Map<String, String> _countyStateCache = {};

  /// State code for a county FIPS, looked up once from the catalog rows.
  String? countyStateOf(String fips) {
    final cached = _countyStateCache[fips];
    if (cached != null) return cached;
    final rows = _db.select(
      'SELECT state_code FROM frequencies WHERE county_fips = ? LIMIT 1',
      [fips],
    );
    if (rows.isEmpty) return null;
    return _countyStateCache[fips] = rows.first['state_code'] as String;
  }

  _Where _buildWhere(FrequencyQuery query) {
    final where = <String>['1=1'];
    final args = <Object?>[];
    var join = '';

    // "City, ST" / "City, State" → city FTS + state constraint (offline).
    var effectiveText = query.text;
    final states = [...query.states];
    if (query.text != null && query.text!.trim().isNotEmpty) {
      final parsed = CityQueryParser.parse(query.text!);
      if (parsed.stateCode != null) {
        effectiveText = parsed.queryText;
        if (states.isEmpty) states.add(parsed.stateCode!);
      }
    }

    final typed = _typedFrequency(effectiveText);
    if (typed != null) {
      where.add('f.frequency_hz >= ? AND f.frequency_hz < ?');
      args.addAll([typed.$1, typed.$2]);
    } else if (effectiveText != null && effectiveText.trim().isNotEmpty) {
      join += ' JOIN freq_fts ON freq_fts.rowid = f.id ';
      where.add('freq_fts MATCH ?');
      args.add(_ftsQuery(effectiveText));
    }
    if (query.bounds != null) {
      join += ' JOIN freq_rtree r ON r.id = f.id ';
      where.add(
        'r.min_lat <= ? AND r.max_lat >= ? AND r.min_lon <= ? AND r.max_lon >= ?',
      );
      args.addAll([
        query.bounds!.maxLat,
        query.bounds!.minLat,
        query.bounds!.maxLon,
        query.bounds!.minLon,
      ]);
    }
    final counties = query.counties;
    String marks(int n) => List.filled(n, '?').join(', ');
    if (counties.isNotEmpty) {
      // Counties narrow the result. A selected state with none of its own
      // counties selected still contributes the whole state.
      final parts = <String>['f.county_fips IN (${marks(counties.length)})'];
      args.addAll(counties);
      final openStates = states
          .where((code) => !counties.any((fips) => countyStateOf(fips) == code))
          .toList();
      if (openStates.isNotEmpty) {
        parts.add('f.state_code IN (${marks(openStates.length)})');
        args.addAll(openStates);
      }
      if (query.includeNationwide) {
        parts.add("f.state_code = '$nationwideState'");
      }
      where.add(parts.length == 1 ? parts.first : '(${parts.join(' OR ')})');
    } else if (states.isNotEmpty) {
      final values = [...states, if (query.includeNationwide) nationwideState];
      where.add(
        values.length == 1
            ? 'f.state_code = ?'
            : 'f.state_code IN (${marks(values.length)})',
      );
      args.addAll(values);
    } else if (!query.includeNationwide) {
      where.add("f.state_code <> '$nationwideState'");
    }
    final services = query.services;
    if (services.isNotEmpty) {
      where.add(
        services.length == 1
            ? 'f.service_type = ?'
            : 'f.service_type IN (${marks(services.length)})',
      );
      args.addAll(services);
    }
    if (query.mode != null && query.mode!.isNotEmpty) {
      where.add('f.mode = ?');
      args.add(query.mode);
    }
    if (query.hasCustomRange) {
      // A custom min/max replaces the quick band picks.
      if (query.minHz != null) {
        where.add('f.frequency_hz >= ?');
        args.add(query.minHz);
      }
      if (query.maxHz != null) {
        where.add('f.frequency_hz <= ?');
        args.add(query.maxHz);
      }
    } else {
      final ranges = <String>[];
      for (final name in query.selectedBands) {
        final band = FrequencyBandPreset.values
            .where((b) => b.name == name || b.label == name)
            .firstOrNull;
        final range = band == null
            ? _bandRange(name)
            : (band.minHz, band.maxHz);
        if (range == null) continue;
        ranges.add('(f.frequency_hz >= ? AND f.frequency_hz <= ?)');
        args.addAll([range.$1, range.$2]);
      }
      if (ranges.isNotEmpty) {
        where.add(
          ranges.length == 1 ? ranges.first : '(${ranges.join(' OR ')})',
        );
      }
    }
    _applyHardwareProfiles(query.hardware, where, args);
    _applySignalModes(query.signals, where, args);
    if (query.favoritesOnly) {
      where.add('f.is_favorite = 1');
    }
    if (query.repeatersOnly) {
      where.add(repeaterSql);
    }
    if (query.toneOnly) {
      where.add(toneSql);
    }
    return _Where(where: where.join(' AND '), args: args, join: join);
  }

  /// Matches [RepeaterInfo.isRepeater]: HearHam repeaters and nodes, channels
  /// whose notes say repeater, and channels with a separate input frequency.
  static const repeaterSql =
      "(f.source = 'HearHam' OR lower(COALESCE(f.notes, '')) LIKE '%repeater%' "
      "OR (f.input_frequency_hz IS NOT NULL AND abs(f.input_frequency_hz - f.frequency_hz) > 1))";

  /// Channels with a PL/CTCSS or DCS tone. Colour-code, NAC and RAN-only
  /// values (stored as `CC 1`, `NAC 293`, `RAN 1`) do not count.
  static const toneSql =
      "((f.tone IS NOT NULL AND trim(f.tone) NOT IN ('', '|') "
      "AND f.tone NOT LIKE 'CC %' AND f.tone NOT LIKE 'NAC %' AND f.tone NOT LIKE 'RAN %') "
      "OR (f.dpl IS NOT NULL AND f.dpl <> ''))";

  /// Lets people type "155.34" or "1020" (AM kHz) into the search box.
  (double, double)? _typedFrequency(String? raw) {
    final text =
        raw?.trim().replaceAll(
          RegExp(r'\s*(mhz|khz)$', caseSensitive: false),
          '',
        ) ??
        '';
    final match = RegExp(r'^(\d{2,4})(?:\.(\d{0,6}))?$').firstMatch(text);
    if (match == null) return null;
    final whole = int.parse(match[1]!);
    if (match[2] == null && whole >= 530 && whole <= 1710) {
      return (whole * 1e3 - 1, whole * 1e3 + 1);
    }
    final start = double.parse(text) * 1e6;
    var width = 1e6;
    for (var i = 0; i < (match[2]?.length ?? 0); i++) {
      width /= 10;
    }
    return (start - 1, start + width - 1);
  }

  String _ftsQuery(String raw) => CityQueryParser.toFtsMatch(raw);

  void _applyHardwareProfiles(
    List<HardwareProfile> profiles,
    List<String> where,
    List<Object?> args,
  ) {
    final parts = <String>[];
    for (final profile in profiles) {
      final single = <String>[];
      _applyHardwareProfile(profile, single, args);
      parts.addAll(single);
    }
    if (parts.isEmpty) return;
    where.add(
      parts.length == 1
          ? parts.first
          : '(${parts.map((p) => '($p)').join(' OR ')})',
    );
  }

  void _applySignalModes(
    List<SignalModeFilter> modes,
    List<String> where,
    List<Object?> args,
  ) {
    final parts = <String>[];
    for (final mode in modes) {
      final single = <String>[];
      _applySignalMode(mode, single, args);
      parts.addAll(single);
    }
    if (parts.isEmpty) return;
    where.add(
      parts.length == 1
          ? parts.first
          : '(${parts.map((p) => '($p)').join(' OR ')})',
    );
  }

  void _applyHardwareProfile(
    HardwareProfile? profile,
    List<String> where,
    List<Object?> args,
  ) {
    if (profile == null) return;
    switch (profile) {
      case HardwareProfile.analogFmHandheld:
        where.add(
          "((f.frequency_hz >= 136e6 AND f.frequency_hz <= 174e6) OR "
          "(f.frequency_hz >= 400e6 AND f.frequency_hz <= 520e6)) AND "
          "f.mode IN ('FM', 'NFM', 'WFM')",
        );
      case HardwareProfile.gmrsFrs:
        // Nationwide GMRS/FRS allocation rows only — do not OR broad UHF ranges.
        where.add("f.service_type = 'GMRS/FRS'");
      case HardwareProfile.marineVhf:
        // Marine service channels only.
        where.add("f.service_type = 'Marine'");
      case HardwareProfile.airbandAm:
        where.add(
          "((f.service_type = 'Aviation') OR "
          "(f.frequency_hz >= 108e6 AND f.frequency_hz < 137e6)) AND "
          "f.mode IN ('AM', 'USB')",
        );
      case HardwareProfile.digitalP25Scanner:
        where.add(
          "(f.mode IN ('P25', 'DMR', 'NXDN', 'D-STAR', 'YSF', 'TETRA', 'Digital') OR "
          "lower(COALESCE(f.notes, '')) LIKE '%dmr%' OR "
          "lower(COALESCE(f.notes, '')) LIKE '%p25%' OR "
          "lower(COALESCE(f.notes, '')) LIKE '%d-star%' OR "
          "lower(COALESCE(f.notes, '')) LIKE '%fusion%' OR "
          "lower(COALESCE(f.notes, '')) LIKE '%nxdn%' OR "
          "lower(COALESCE(f.tone, '')) LIKE '%nac %' OR "
          "lower(COALESCE(f.tone, '')) LIKE '%cc %')",
        );
    }
  }

  void _applySignalMode(
    SignalModeFilter? mode,
    List<String> where,
    List<Object?> args,
  ) {
    if (mode == null) return;
    switch (mode) {
      case SignalModeFilter.fm:
        where.add("f.mode IN ('FM', 'NFM', 'WFM')");
      case SignalModeFilter.am:
        where.add("f.mode IN ('AM', 'USB')");
      case SignalModeFilter.dmr:
        where.add(
          "(f.mode = 'DMR' OR lower(COALESCE(f.notes, '')) LIKE '%dmr%' OR "
          "lower(COALESCE(f.tone, '')) LIKE '%cc %')",
        );
      case SignalModeFilter.p25:
        where.add(
          "(f.mode = 'P25' OR lower(COALESCE(f.notes, '')) LIKE '%p25%' OR "
          "lower(COALESCE(f.tone, '')) LIKE '%nac %')",
        );
      case SignalModeFilter.dstar:
        where.add(
          "(f.mode = 'D-STAR' OR lower(COALESCE(f.notes, '')) LIKE '%d-star%' OR "
          "lower(COALESCE(f.notes, '')) LIKE '%dstar%')",
        );
      case SignalModeFilter.c4fmFusion:
        where.add(
          "(f.mode = 'YSF' OR lower(COALESCE(f.notes, '')) LIKE '%fusion%' OR "
          "lower(COALESCE(f.notes, '')) LIKE '%c4fm%' OR "
          "lower(COALESCE(f.notes, '')) LIKE '%ysf%')",
        );
      case SignalModeFilter.nxdn:
        where.add(
          "(f.mode = 'NXDN' OR lower(COALESCE(f.notes, '')) LIKE '%nxdn%' OR "
          "lower(COALESCE(f.tone, '')) LIKE '%ran %')",
        );
    }
  }

  (double, double)? _bandRange(String band) {
    switch (band) {
      case 'HF':
        return (0, 30e6);
      case 'VHF Low':
        return (30e6, 88e6);
      case 'Broadcast FM':
        return (88e6, 108e6);
      case 'Aviation':
        return (108e6, 137e6);
      case 'VHF':
        return (137e6, 174e6);
      case 'UHF':
        return (400e6, 512e6);
      case '700 MHz':
        return (698e6, 806e6);
      case '800 MHz':
        return (806e6, 960e6);
      default:
        return null;
    }
  }

  List<Map<String, Object?>> stateSummaries() {
    return _db
        .select('''
          SELECT state_code, COUNT(*) AS n, COUNT(DISTINCT county_fips) AS counties
          FROM frequencies GROUP BY state_code ORDER BY state_code
        ''')
        .map((row) => Map<String, Object?>.from(row))
        .toList();
  }

  List<Map<String, Object?>> countySummaries(String stateCode) {
    return _db
        .select(
          '''
          SELECT county_fips, county_name, COUNT(*) AS n
          FROM frequencies WHERE state_code = ?
          GROUP BY county_fips, county_name
          ORDER BY county_name
          ''',
          [stateCode],
        )
        .map((row) => Map<String, Object?>.from(row))
        .toList();
  }

  int deletePackRecords(String packId, {bool preserveFavorites = false}) {
    // County packs carry the FIPS code, which is indexed.
    final fips = packId.split('-').last;
    _db.execute(
      preserveFavorites
          ? 'DELETE FROM frequencies WHERE county_fips = ? AND pack_id = ? AND is_favorite = 0'
          : 'DELETE FROM frequencies WHERE county_fips = ? AND pack_id = ?',
      [fips, packId],
    );
    return _db.updatedRows;
  }

  int deleteStateCatalogRows(
    String stateCode, {
    bool preserveFavorites = true,
  }) {
    _db.execute(
      preserveFavorites
          ? "DELETE FROM frequencies WHERE state_code = ? AND $_catalogRows AND is_favorite = 0"
          : "DELETE FROM frequencies WHERE state_code = ? AND $_catalogRows",
      [stateCode.toUpperCase()],
    );
    return _db.updatedRows;
  }

  /// Replaces nationwide catalog rows and saves the updated index together.
  void saveUpdatedCatalogIndex(
    String indexJson, {
    List<FrequencyRecord>? nationwide,
  }) {
    final stmt = _db.prepare(_insertSql);
    try {
      _db.execute('BEGIN IMMEDIATE');
      try {
        if (nationwide != null) {
          deleteStateCatalogRows('US', preserveFavorites: false);
          for (final r in nationwide) {
            stmt.execute(_values(r));
          }
        }
        setMeta('catalog_updated_index', indexJson);
        _db.execute('COMMIT');
      } catch (_) {
        _db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      stmt.close();
    }
  }

  /// Channels per county for the map bubbles, using the active filter.
  Map<String, int> countsByCounty(FrequencyQuery query) {
    final built = _buildWhere(
      query.copyWith(includeNationwide: false, receivableOnly: false),
    );
    final rows = _db.select(
      'SELECT f.county_fips AS fips, COUNT(*) AS n FROM frequencies f '
      '${built.join} WHERE ${built.where} GROUP BY f.county_fips',
      built.args,
    );
    return {for (final row in rows) row['fips'] as String: row['n'] as int};
  }

  /// Transmitter sites in view, one entry per location.
  List<SiteGroup> sites(
    GeoBounds bounds,
    FrequencyQuery filter, {
    int limit = 1200,
  }) {
    final built = _buildWhere(filter.copyWith(bounds: bounds));
    final rows = _db.select(
      '''
      SELECT f.*, COUNT(DISTINCT COALESCE(f.callsign, '') || f.frequency_hz) AS site_count, COUNT(DISTINCT f.service_type) AS site_services
      FROM frequencies f ${built.join}
      WHERE ${built.where}
      GROUP BY f.latitude, f.longitude LIMIT ?
      ''',
      [...built.args, limit],
    );
    return [
      for (final row in rows)
        SiteGroup(
          sample: FrequencyRecord.fromRow(row),
          count: row['site_count'] as int,
          mixed: (row['site_services'] as int) > 1,
        ),
    ];
  }

  List<FrequencyRecord> atSite(
    double latitude,
    double longitude,
    FrequencyQuery filter,
  ) {
    const pad = 0.0005;
    return spatial(
          GeoBounds(
            minLat: latitude - pad,
            maxLat: latitude + pad,
            minLon: longitude - pad,
            maxLon: longitude + pad,
          ),
          filter: filter,
          limit: 2000,
        )
        .where((r) => r.latitude == latitude && r.longitude == longitude)
        .toList()
      ..sort((a, b) => a.frequencyHz.compareTo(b.frequencyHz));
  }

  int frequencyCount() {
    return _db.select('SELECT COUNT(*) AS n FROM frequencies').first['n']
        as int;
  }

  void upsertPack(PackInfo pack) {
    _db.execute(
      '''
      INSERT INTO packs (
        pack_id, state_code, county_fips, county_name, version, record_count,
        estimated_bytes, actual_bytes, tile_bytes, status, progress, updated_at, error
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(pack_id) DO UPDATE SET
        version=excluded.version,
        record_count=excluded.record_count,
        estimated_bytes=excluded.estimated_bytes,
        actual_bytes=excluded.actual_bytes,
        tile_bytes=excluded.tile_bytes,
        status=excluded.status,
        progress=excluded.progress,
        updated_at=excluded.updated_at,
        error=excluded.error
      ''',
      [
        pack.packId,
        pack.stateCode,
        pack.countyFips,
        pack.countyName,
        pack.version,
        pack.recordCount,
        pack.estimatedBytes,
        pack.actualBytes,
        pack.tileBytes,
        pack.status.name,
        pack.progress,
        pack.updatedAt?.toIso8601String(),
        pack.error,
      ],
    );
  }

  List<PackInfo> installedPacks() {
    return _db
        .select('SELECT * FROM packs ORDER BY state_code, county_name')
        .map(_packFrom)
        .toList();
  }

  PackInfo _packFrom(Row row) {
    return PackInfo(
      packId: row['pack_id'] as String,
      stateCode: row['state_code'] as String,
      stateName: row['state_code'] as String,
      countyFips: row['county_fips'] as String?,
      countyName: row['county_name'] as String?,
      version: row['version'] as String,
      recordCount: row['record_count'] as int,
      estimatedBytes: row['estimated_bytes'] as int,
      actualBytes: row['actual_bytes'] as int,
      tileBytes: row['tile_bytes'] as int,
      status: PackStatus.values.firstWhere(
        (s) => s.name == row['status'],
        orElse: () => PackStatus.available,
      ),
      progress: (row['progress'] as num).toDouble(),
      updatedAt: row['updated_at'] == null
          ? null
          : DateTime.tryParse(row['updated_at'] as String),
      error: row['error'] as String?,
    );
  }

  PackInfo? packById(String packId) {
    final rows = _db.select('SELECT * FROM packs WHERE pack_id = ?', [packId]);
    return rows.isEmpty ? null : _packFrom(rows.first);
  }

  void clearPackTiles() => _db.execute('UPDATE packs SET tile_bytes = 0');

  void deletePackRow(String packId) {
    _db.execute('DELETE FROM packs WHERE pack_id = ?', [packId]);
    _db.execute('DELETE FROM download_jobs WHERE pack_id = ?', [packId]);
  }

  void upsertJob({
    required String jobId,
    required String packId,
    required String kind,
    required String status,
    required int completed,
    required int total,
    String? cursor,
  }) {
    _db.execute(
      '''
      INSERT INTO download_jobs(job_id, pack_id, kind, status, completed_units, total_units, cursor, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(job_id) DO UPDATE SET
        status=excluded.status,
        completed_units=excluded.completed_units,
        total_units=excluded.total_units,
        cursor=excluded.cursor,
        updated_at=excluded.updated_at
      ''',
      [
        jobId,
        packId,
        kind,
        status,
        completed,
        total,
        cursor,
        DateTime.now().toIso8601String(),
      ],
    );
  }

  Map<String, Object?>? job(String jobId) {
    final rows = _db.select('SELECT * FROM download_jobs WHERE job_id = ?', [
      jobId,
    ]);
    if (rows.isEmpty) return null;
    return Map<String, Object?>.from(rows.first);
  }

  int databaseFileBytes() {
    if (path == null) {
      final pageCount =
          _db.select('PRAGMA page_count').first.values.first as int;
      final pageSize = _db.select('PRAGMA page_size').first.values.first as int;
      return pageCount * pageSize;
    }
    final file = File(path!);
    var total = file.existsSync() ? file.lengthSync() : 0;
    final wal = File('$path-wal');
    final shm = File('$path-shm');
    if (wal.existsSync()) total += wal.lengthSync();
    if (shm.existsSync()) total += shm.lengthSync();
    return total;
  }
}

/// One transmitter location on the map and how many channels share it.
class SiteGroup {
  const SiteGroup({
    required this.sample,
    required this.count,
    required this.mixed,
  });
  final FrequencyRecord sample;
  final int count;
  final bool mixed;
}

class _Where {
  const _Where({required this.where, required this.args, required this.join});
  final String where;
  final List<Object?> args;
  final String join;
}
