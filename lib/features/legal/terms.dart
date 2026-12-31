import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';

class Terms {
  static const currentVersion = '2026-12-30';
  static const acceptedVersionKey = 'accepted_terms_version';
  static const termsAsset = 'assets/legal/terms.md';
  static const noticeAsset = 'assets/legal/before_you_start.md';
  static const privacyUrl = 'https://appversed.com/radio-atlas/privacy.html';
  static const externalLinks = MethodChannel(
    'com.radioatlas.radio_atlas/external_links',
  );

  /// Unrelated existing widget tests use this to start past the notice.
  /// Dedicated terms tests disable it. Never enabled in the application.
  @visibleForTesting
  static bool debugBypassInTests = false;

  static bool get bypassed => kDebugMode && debugBypassInTests;

  /// Version checked by the app; overridable only to test a terms revision.
  @visibleForTesting
  static String? debugVersionOverride;

  static String get requiredVersion =>
      (kDebugMode ? debugVersionOverride : null) ?? currentVersion;

  static Future<bool> isAccepted() async {
    if (bypassed) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.get(acceptedVersionKey) == requiredVersion;
    } catch (_) {
      return false;
    }
  }

  static Future<void> accept() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(acceptedVersionKey, requiredVersion);
    if (!saved) throw StateError('Could not save agreement');
  }
}

class TermsGate extends StatefulWidget {
  const TermsGate({super.key, required this.child});

  final Widget child;

  @override
  State<TermsGate> createState() => _TermsGateState();
}

class _TermsGateState extends State<TermsGate> {
  bool? _accepted;
  LegalDocument? _notice;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (Terms.bypassed) {
      _accepted = true;
    } else {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final accepted = await Terms.isAccepted();
    LegalDocument? notice;
    if (!accepted) {
      try {
        notice = await LegalDocument.load(Terms.noticeAsset);
      } catch (_) {
        // Do not allow entry or agreement if the notice cannot be displayed.
      }
    }
    if (!mounted) return;
    setState(() {
      _accepted = accepted;
      _notice = notice;
      if (!accepted && notice == null) {
        _error = 'Could not load the notice. Exit and reopen the app.';
      }
    });
  }

  Future<void> _agree() async {
    if (_saving || _notice == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Terms.accept();
      if (!mounted) return;
      setState(() {
        _accepted = true;
        _saving = false;
      });
      unawaited(context.read<AppController>().onTermsAccepted());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save your agreement. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_accepted == true) return widget.child;
    if (_accepted == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final notice = _notice;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(SystemNavigator.pop());
      },
      child: Scaffold(
        key: const ValueKey('terms-notice'),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Icon(
                            Icons.radar_rounded,
                            size: 44,
                            color: AppTheme.teal,
                          ),
                          const SizedBox(height: 20),
                          if (notice != null)
                            notice.render(context, noticeLinks: true),
                          if (notice != null)
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                TextButton.icon(
                                  key: const ValueKey('terms-notice-read'),
                                  onPressed: () => openTerms(context),
                                  icon: const Icon(Icons.description_outlined),
                                  label: const Text('Terms of Use'),
                                ),
                                TextButton.icon(
                                  key: const ValueKey('terms-notice-privacy'),
                                  onPressed: () => openPrivacyPolicy(context),
                                  icon: const Icon(Icons.open_in_new),
                                  label: const Text('Privacy Policy'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null) ...[
                          Text(
                            _error!,
                            style: TextStyle(color: AppTheme.danger),
                          ),
                          const SizedBox(height: 8),
                        ],
                        FilledButton(
                          key: const ValueKey('terms-agree'),
                          onPressed: _saving || notice == null ? null : _agree,
                          child: const Text('Agree and continue'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          key: const ValueKey('terms-exit'),
                          onPressed: _saving
                              ? null
                              : () => unawaited(SystemNavigator.pop()),
                          child: const Text('Exit'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void openTerms(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const TermsPage()));
}

const sourceCodeUrl = 'https://github.com/luckystu28/radio-atlas';

Future<void> openPrivacyPolicy(BuildContext context) =>
    openExternalLink(context, title: 'Privacy Policy', url: Terms.privacyUrl);

Future<void> openExternalLink(
  BuildContext context, {
  required String title,
  required String url,
}) async {
  final controller = context.read<AppController>();
  if (!controller.strictOffline) {
    try {
      final opened = await Terms.externalLinks.invokeMethod<bool>('openUrl', {
        'url': url,
      });
      if (opened == true) return;
    } catch (_) {
      // Show the address if no browser can be opened.
    }
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SelectableText(url),
      actions: [
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: url)),
          child: const Text('Copy link'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

class TermsPage extends StatefulWidget {
  const TermsPage({super.key});

  @override
  State<TermsPage> createState() => _TermsPageState();
}

class _TermsPageState extends State<TermsPage> {
  late final Future<LegalDocument> _document = LegalDocument.load(
    Terms.termsAsset,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('terms-page'),
      appBar: AppBar(title: const Text('Terms of Use')),
      body: SafeArea(
        child: FutureBuilder<LegalDocument>(
          future: _document,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Text('Could not load the Terms of Use.'),
              );
            }
            final document = snapshot.data;
            if (document == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return SingleChildScrollView(
              key: const ValueKey('terms-content'),
              padding: const EdgeInsets.all(20),
              child: document.render(context),
            );
          },
        ),
      ),
    );
  }
}

/// Renders the headings and bold text used by the bundled legal documents.
class LegalDocument {
  const LegalDocument(this.source);

  final String source;

  static Future<LegalDocument> load(String asset) async =>
      LegalDocument(await rootBundle.loadString(asset, cache: false));

  List<TextSpan> _spans(String text) {
    final spans = <TextSpan>[];
    final parts = text.split('**');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isEmpty) continue;
      spans.add(
        TextSpan(
          text: parts[i],
          style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null,
        ),
      );
    }
    return spans;
  }

  static const termsUrl = 'https://appversed.com/radio-atlas/terms.html';

  Widget render(BuildContext context, {bool noticeLinks = false}) {
    var text = source.trim();
    if (noticeLinks) {
      text = text
          .replaceAll(' ($termsUrl)', '')
          .replaceAll(' (${Terms.privacyUrl})', '');
    }
    final paragraphs = text.split(RegExp(r'\n\s*\n'));
    for (var i = 0; i < paragraphs.length; i++) {
      final paragraph = paragraphs[i];
      final newline = paragraph.indexOf(String.fromCharCode(10));
      if (paragraph.startsWith('# ') && newline > 0) {
        paragraphs[i] = paragraph.substring(0, newline);
        paragraphs.insert(i + 1, paragraph.substring(newline + 1));
      }
    }
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final paragraph in paragraphs)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text.rich(
                TextSpan(
                  children: _spans(
                    paragraph.startsWith('# ')
                        ? paragraph.substring(2)
                        : paragraph,
                  ),
                ),
                style:
                    paragraph.startsWith('# ') ||
                        paragraph == '**Before you start**'
                    ? Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                      )
                    : TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 15,
                        height: 1.45,
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
