class ColumnMapping {
  ColumnMapping(this.columnByField);

  final Map<String, String> columnByField;

  String? columnFor(String field) => columnByField[field];
}

class ColumnMapper {
  static const fieldAliases = <String, List<String>>{
    'frequency': [
      'frequency',
      'frequency_hz',
      'frequency_mhz',
      'output frequency',
      'output freq',
      'freq',
      'rx frequency',
      'rx freq',
      'output',
    ],
    'input_frequency': [
      'input frequency',
      'input freq',
      'input_frequency_hz',
      'input',
      'tx frequency',
    ],
    'offset': ['offset', 'offset_hz', 'repeater offset'],
    'mode': ['mode', 'modulation', 'emission', 'type'],
    'tone': ['tone', 'pl', 'ctcss', 'pl/dpl', 'tone/nac', 'rToneFreq'],
    'dpl': ['dpl', 'dcs', 'dtcs', 'DtcsCode'],
    'nac': ['nac', 'p25 nac'],
    'color_code': ['color code', 'cc', 'color_code'],
    'callsign': ['callsign', 'call sign', 'call_sign', 'call'],
    'licensee': ['licensee', 'license', 'owner', 'name'],
    'agency': ['agency', 'description', 'alpha tag', 'alpha', 'department'],
    'service_type': ['service_type', 'service', 'category', 'class'],
    'state_code': ['state_code', 'state', 'st'],
    'county_name': ['county_name', 'county', 'cnty'],
    'county_fips': ['county_fips', 'fips', 'county fips'],
    'latitude': ['latitude', 'lat'],
    'longitude': ['longitude', 'lon', 'long', 'lng'],
    'erp_watts': ['erp_watts', 'erp', 'power', 'watts'],
    'haat_meters': ['haat_meters', 'haat', 'haat_m', 'antenna haat'],
    'city': ['city', 'location', 'locale'],
    'notes': ['notes', 'comment', 'comments', 'remarks'],
  };

  static ColumnMapping autoMap(List<String> headers) {
    final normalized = {
      for (final header in headers) header: _norm(header),
    };
    final mapping = <String, String>{};
    for (final entry in fieldAliases.entries) {
      for (final header in headers) {
        if (entry.value.map(_norm).contains(normalized[header])) {
          mapping[entry.key] = header;
          break;
        }
      }
    }
    return ColumnMapping(mapping);
  }

  static String _norm(String value) =>
      value.trim().toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');
}
