// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cross_file/cross_file.dart';

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/network/connectivity_probe.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/presets/preset_models.dart';
import 'package:radio_atlas/features/legal/terms.dart';
import 'package:radio_atlas/features/presets/presets_page.dart';
import 'package:radio_atlas/features/settings/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_assets.dart';

final class _PickedFile extends PlatformFile {
  _PickedFile(this.name, this.bytes);
  @override
  final String name;
  final Uint8List bytes;
  @override
  Uri get uri => Uri.dataFromBytes(bytes);
  @override
  XFile get xFile => XFile.fromData(bytes, name: name);
  @override
  int? lengthSync() => bytes.length;
  @override
  Future<int?> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

class _Picker extends FilePickerPlatform {
  Uint8List? saved;
  Object? saveError;
  Completer<Uri?>? pending;
  PlatformFile? picked;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved = bytes;
    if (saveError != null) throw saveError!;
    if (pending != null) return pending!.future;
    return Uri.parse('file:///tmp/preset.csv');
  }

  @override
  Future<PlatformFile?> pickFile({
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => picked;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late AppDatabase db;
  late AppController controller;
  late _Picker picker;
  late FilePickerPlatform original;

  Future<void> setup(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 10000);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      Terms.acceptedVersionKey: Terms.currentVersion,
      AppController.autoUpdateModeKey: 'off',
    });
    root = Directory.systemTemp.createTempSync('ra_export_ui');
    db = AppDatabase.memory();
    original = FilePickerPlatform.instance;
    picker = _Picker();
    FilePickerPlatform.instance = picker;
    await tester.runAsync(() async {
      final services = await AppServices.fromParts(
        db: db,
        root: root,
        index: loadIndex(),
        loadState: loadStateFile,
        networkGate: NetworkGate(strictOffline: true),
        connectivityProbe: FakeConnectivityProbe(NetworkStatus.wifiUnmetered),
        usePlaceholderTiles: true,
      );
      controller = AppController(services);
      await controller.init();
    });
    controller.lastPreset = const GeneratedPreset(
      format: PresetFormat.chirpCsv,
      filename: 'preset.csv',
      mimeType: 'text/csv',
      contents: 'Name\nCafé · 東京\n',
      rows: [],
      skipped: 0,
      warnings: [],
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: MaterialApp(
          theme: AppTheme.build(controller.activePalette),
          home: page,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    FilePickerPlatform.instance = original;
    controller.dispose();
    db.close();
    root.deleteSync(recursive: true);
  }

  Future<void> tapExport(WidgetTester tester) async {
    final button = find.text('Export / share');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('preset export saves UTF-8 bytes', (tester) async {
    await setup(tester, const PresetsPage());
    await tapExport(tester);
    expect(picker.saved, utf8.encode('Name\nCafé · 東京\n'));
    expect(find.textContaining('Exported '), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('preset export shows a save error', (tester) async {
    await setup(tester, const PresetsPage());
    picker.saveError = const FileSystemException('disk full');
    await tapExport(tester);
    expect(find.textContaining('Could not export preset.csv'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('preset export ignores completion after disposal', (
    tester,
  ) async {
    await setup(tester, const PresetsPage());
    picker.pending = Completer<Uri?>();
    await tapExport(tester);
    await tester.pumpWidget(const SizedBox());
    picker.pending!.complete(null);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('settings imports a Windows-1252 CSV', (tester) async {
    await setup(tester, const SettingsPage());
    picker.picked = _PickedFile(
      'legacy.csv',
      Uint8List.fromList(
        latin1.encode('frequency,callsign\n146.745,Caf\u00e9\n'),
      ),
    );
    final button = find.text('Import');
    await tester.ensureVisible(button.first);
    await tester.tap(button.first);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      db.raw
          .select(
            "SELECT callsign FROM frequencies WHERE source = 'csv-import'",
          )
          .map((r) => r['callsign'])
          .toList(),
      ['Café'],
    );
    await cleanup(tester);
  });
}
