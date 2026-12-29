/// Basemaps the app can show. None of these needs an API key.
enum MapStyle {
  topo(
    label: 'Topo',
    url: 'https://basemap.nationalmap.gov/arcgis/rest/services/USGSTopo/MapServer/tile/{z}/{y}/{x}',
    maxNativeZoom: 16,
    attribution: 'USGS The National Map',
    downloadable: true,
  ),
  street(
    label: 'Street',
    url: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
    maxNativeZoom: 17,
    attribution: 'Esri, HERE, Garmin, USGS, OpenStreetMap contributors',
  ),
  dark(
    label: 'Dark',
    url: 'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}',
    labelsUrl:
        'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Reference/MapServer/tile/{z}/{y}/{x}',
    maxNativeZoom: 16,
    attribution: 'Esri, HERE, Garmin, OpenStreetMap contributors',
  ),
  satellite(
    label: 'Satellite',
    url: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
    maxNativeZoom: 17,
    attribution: 'Esri, Maxar, Earthstar Geographics',
  );

  const MapStyle({
    required this.label,
    required this.url,
    required this.maxNativeZoom,
    required this.attribution,
    this.labelsUrl,
    this.downloadable = false,
  });

  final String label;
  final String url;
  final String? labelsUrl;
  final int maxNativeZoom;
  final String attribution;

  /// Only the public-domain USGS map is bulk-downloaded for offline packs.
  /// The others are cached as they are viewed.
  final bool downloadable;

  Uri tileUri(int z, int x, int y, {bool labels = false}) => Uri.parse(
    (labels ? labelsUrl! : url)
        .replaceAll('{z}', '$z')
        .replaceAll('{x}', '$x')
        .replaceAll('{y}', '$y'),
  );

  static MapStyle byName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => MapStyle.topo);
}
