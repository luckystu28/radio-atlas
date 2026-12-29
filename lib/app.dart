import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'features/shell/home_shell.dart';

class RadioAtlasApp extends StatelessWidget {
  const RadioAtlasApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Radio Atlas',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const HomeShell(),
    );
  }
}
