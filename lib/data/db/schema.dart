/// SQLite schema tuned for multi-GB frequency catalogs.
class RadioSchema {
  static const version = 2;

  static const createStatements = <String>[
    '''
    CREATE TABLE IF NOT EXISTS frequencies (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      frequency_hz REAL NOT NULL,
      input_frequency_hz REAL,
      offset_hz REAL,
      mode TEXT NOT NULL,
      tone TEXT,
      dpl TEXT,
      nac TEXT,
      color_code TEXT,
      callsign TEXT,
      licensee TEXT,
      agency TEXT,
      service_type TEXT NOT NULL,
      state_code TEXT NOT NULL,
      county_name TEXT NOT NULL,
      county_fips TEXT NOT NULL,
      latitude REAL,
      longitude REAL,
      erp_watts REAL,
      haat_meters REAL,
      source TEXT,
      pack_id TEXT,
      notes TEXT,
      city TEXT,
      is_favorite INTEGER NOT NULL DEFAULT 0
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS packs (
      pack_id TEXT PRIMARY KEY,
      state_code TEXT NOT NULL,
      county_fips TEXT,
      county_name TEXT,
      version TEXT NOT NULL,
      record_count INTEGER NOT NULL DEFAULT 0,
      estimated_bytes INTEGER NOT NULL DEFAULT 0,
      actual_bytes INTEGER NOT NULL DEFAULT 0,
      tile_bytes INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL,
      progress REAL NOT NULL DEFAULT 0,
      updated_at TEXT,
      error TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS download_jobs (
      job_id TEXT PRIMARY KEY,
      pack_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      status TEXT NOT NULL,
      completed_units INTEGER NOT NULL DEFAULT 0,
      total_units INTEGER NOT NULL DEFAULT 0,
      cursor TEXT,
      updated_at TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS meta (
      key TEXT PRIMARY KEY,
      value TEXT
    )
    ''',
  ];

  /// Indexes are separate so a bulk load can drop and rebuild them.
  static const createIndexes = <String>[
    'CREATE INDEX IF NOT EXISTS idx_freq_state_hz ON frequencies(state_code, frequency_hz)',
    'CREATE INDEX IF NOT EXISTS idx_freq_county_hz ON frequencies(county_fips, frequency_hz)',
    'CREATE INDEX IF NOT EXISTS idx_freq_hz2 ON frequencies(frequency_hz)',
    'CREATE INDEX IF NOT EXISTS idx_freq_list ON frequencies((frequency_hz < 30000000), frequency_hz)',
    'CREATE INDEX IF NOT EXISTS idx_freq_service_county ON frequencies(service_type, county_fips, frequency_hz)',
    'CREATE INDEX IF NOT EXISTS idx_freq_favorites ON frequencies(is_favorite) WHERE is_favorite = 1',
    'CREATE INDEX IF NOT EXISTS idx_freq_state_city ON frequencies(state_code, city COLLATE NOCASE)',
  ];

  static const dropDerived = <String>[
    'DROP TRIGGER IF EXISTS freq_ai',
    'DROP TRIGGER IF EXISTS freq_ad',
    'DROP TRIGGER IF EXISTS freq_au',
    'DROP TABLE IF EXISTS freq_fts',
    'DROP TABLE IF EXISTS freq_rtree',
    'DROP INDEX IF EXISTS idx_freq_state',
    'DROP INDEX IF EXISTS idx_freq_county',
    'DROP INDEX IF EXISTS idx_freq_hz',
    'DROP INDEX IF EXISTS idx_freq_service',
    'DROP INDEX IF EXISTS idx_freq_pack',
    'DROP INDEX IF EXISTS idx_freq_fav',
    'DROP INDEX IF EXISTS idx_freq_state_hz',
    'DROP INDEX IF EXISTS idx_freq_county_hz',
    'DROP INDEX IF EXISTS idx_freq_hz2',
    'DROP INDEX IF EXISTS idx_freq_list',
    'DROP INDEX IF EXISTS idx_freq_service_county',
    'DROP INDEX IF EXISTS idx_freq_favorites',
    'DROP INDEX IF EXISTS idx_freq_state_city',
  ];

  static const createSearch = <String>[
    '''
    CREATE VIRTUAL TABLE IF NOT EXISTS freq_fts USING fts5(
      callsign,
      licensee,
      agency,
      county_name,
      city,
      notes,
      state_code,
      service_type,
      content='frequencies',
      content_rowid='id'
    )
    ''',
    '''
    CREATE VIRTUAL TABLE IF NOT EXISTS freq_rtree USING rtree(
      id,
      min_lat, max_lat,
      min_lon, max_lon
    )
    ''',
  ];

  static const createTriggers = <String>[
    '''
    CREATE TRIGGER IF NOT EXISTS freq_ai AFTER INSERT ON frequencies BEGIN
      INSERT INTO freq_fts(rowid, callsign, licensee, agency, county_name, city, notes, state_code, service_type)
      VALUES (new.id, new.callsign, new.licensee, new.agency, new.county_name, new.city, new.notes, new.state_code, new.service_type);
      INSERT INTO freq_rtree(id, min_lat, max_lat, min_lon, max_lon)
      SELECT new.id, new.latitude, new.latitude, new.longitude, new.longitude
      WHERE new.latitude IS NOT NULL AND new.longitude IS NOT NULL;
    END
    ''',
    '''
    CREATE TRIGGER IF NOT EXISTS freq_ad AFTER DELETE ON frequencies BEGIN
      INSERT INTO freq_fts(freq_fts, rowid, callsign, licensee, agency, county_name, city, notes, state_code, service_type)
      VALUES ('delete', old.id, old.callsign, old.licensee, old.agency, old.county_name, old.city, old.notes, old.state_code, old.service_type);
      DELETE FROM freq_rtree WHERE id = old.id;
    END
    ''',
    '''
    CREATE TRIGGER IF NOT EXISTS freq_au AFTER UPDATE OF callsign, licensee, agency, county_name, city, notes, state_code, service_type, latitude, longitude ON frequencies BEGIN
      INSERT INTO freq_fts(freq_fts, rowid, callsign, licensee, agency, county_name, city, notes, state_code, service_type)
      VALUES ('delete', old.id, old.callsign, old.licensee, old.agency, old.county_name, old.city, old.notes, old.state_code, old.service_type);
      INSERT INTO freq_fts(rowid, callsign, licensee, agency, county_name, city, notes, state_code, service_type)
      VALUES (new.id, new.callsign, new.licensee, new.agency, new.county_name, new.city, new.notes, new.state_code, new.service_type);
      DELETE FROM freq_rtree WHERE id = old.id;
      INSERT INTO freq_rtree(id, min_lat, max_lat, min_lon, max_lon)
      SELECT new.id, new.latitude, new.latitude, new.longitude, new.longitude
      WHERE new.latitude IS NOT NULL AND new.longitude IS NOT NULL;
    END
    ''',
  ];
}
