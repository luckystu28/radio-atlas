import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../data/packs/map_style.dart';
import '../../data/packs/tile_cache.dart';

class CachedTileProvider extends TileProvider {
  CachedTileProvider(this.cache, this.style, {this.labels = false});

  final TileCache cache;
  final MapStyle style;
  final bool labels;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return CachedTileImage(cache, style, labels, coordinates.z, coordinates.x, coordinates.y);
  }
}

class PlaceholderTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(TileProvider.transparentImage);
  }
}

class CachedTileImage extends ImageProvider<CachedTileImage> {
  const CachedTileImage(this.cache, this.style, this.labels, this.z, this.x, this.y);

  final TileCache cache;
  final MapStyle style;
  final bool labels;
  final int z;
  final int x;
  final int y;

  @override
  Future<CachedTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<CachedTileImage>(this);

  @override
  ImageStreamCompleter loadImage(CachedTileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    var bytes = await cache.getTile(z, x, y, style: style, labels: labels);
    if (bytes == null) {
      // Show a clear tile for now, but don't remember it, so a later pan or
      // reconnect asks for the real one again.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      bytes = TileProvider.transparentImage;
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is CachedTileImage &&
      other.style == style &&
      other.labels == labels &&
      other.z == z &&
      other.x == x &&
      other.y == y;

  @override
  int get hashCode => Object.hash(style, labels, z, x, y);
}
