/// Basemaps the app can show. None of these needs an API key.
enum MapStyle {
  topo(
    label: 'Topo',
    url: 'https://basemap.nationalmap.gov/arcgis/rest/services/USGSTopo/MapServer/tile/{z}/{y}/{x}',
    maxNativeZoom: 16,
    attribution: 'USGS The National Map',
    downloadable: true,
  );

  const MapStyle({
    required this.label,
    required this.url,
    required this.maxNativeZoom,
    required this.attribution,
    this.downloadable = false,
  });

  final String label;
  final String url;
  final int maxNativeZoom;
  final String attribution;

  /// The public-domain USGS map can be bulk-downloaded for offline packs.
  final bool downloadable;

  Uri tileUri(int z, int x, int y) => Uri.parse(
    url.replaceAll('{z}', '$z').replaceAll('{x}', '$x').replaceAll('{y}', '$y'),
  );

  static MapStyle byName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => MapStyle.topo);
}
