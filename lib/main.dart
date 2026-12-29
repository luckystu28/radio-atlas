import 'dart:io';

import 'package:flutter/widgets.dart';

import 'core/network/network_gate.dart';
import 'features/setup/startup.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = StrictOfflineHttpOverrides();
  runApp(const Startup());
}
