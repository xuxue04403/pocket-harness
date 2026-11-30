import 'package:dsh_link/dsh_link.dart';
import 'package:material_ui/material_ui.dart';

import 'pages/hosts_page.dart';
import 'storage/host_store.dart';

/// A pairing code supplied at build or run time, used to seed a Host list.
///
/// This exists so an automated smoke run can reach a real Host without a
/// camera; a normal build leaves it empty because the value is absent unless
/// `--dart-define=POCKET_HARNESS_PAIR_TICKET=...` is passed.
const String _seededTicket = String.fromEnvironment('POCKET_HARNESS_PAIR_TICKET');

/// Root of the phone app.
///
/// One screen deep so far: the Host list, which is where both a first pairing
/// and a return visit start. Sessions hang off the Host the person picks.
class PocketHarnessApp extends StatefulWidget {
  const PocketHarnessApp({super.key});

  @override
  State<PocketHarnessApp> createState() => _PocketHarnessAppState();
}

class _PocketHarnessAppState extends State<PocketHarnessApp> {
  late final Future<HostStore> _store = _bootstrap();

  /// Opens storage and, when a code was supplied at launch, records it.
  ///
  /// The record is refreshed on every launch rather than only on the first one:
  /// the pairing secret inside a ticket is rotated by the Host every ten
  /// minutes, so a seeded ticket that is stored once goes stale while the saved
  /// Host entry lives on and keeps failing with `bad-proof`.
  Future<HostStore> _bootstrap() async {
    final store = await HostStore.open();
    if (_seededTicket.isEmpty) return store;
    try {
      await store.saveHost(PairingTicket.decode(_seededTicket));
    } on FormatException {
      // A malformed build-time value is ignored: the normal pairing flow still
      // works, and failing to start would be worse than starting unpaired.
    }
    return store;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pocket Harness',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: FutureBuilder<HostStore>(
        future: _store,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _StartupError(message: '${snapshot.error}');
          }
          if (!snapshot.hasData) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return HostsPage(store: snapshot.data!);
        },
      ),
    );
  }

  /// One theme for both brightnesses.
  ///
  /// The stock M3 type scale is tuned for a desktop window: on a phone the body
  /// text is small, the line spacing is tight, and long Chinese paragraphs read
  /// as a wall. Raising the body size and line height is most of what makes the
  /// screens look like an app rather than a debug view.
  static ThemeData _theme(Brightness brightness) {
    const seed = Color(0xFF1F6F5C);
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);
    final text = base.textTheme;
    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0.5,
        titleTextStyle: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: scheme.onSurface,
        ),
      ),
      textTheme: text.copyWith(
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        bodyLarge: text.bodyLarge?.copyWith(fontSize: 15.5, height: 1.55),
        bodyMedium: text.bodyMedium?.copyWith(fontSize: 14.5, height: 1.55),
        bodySmall: text.bodySmall?.copyWith(fontSize: 12.5, height: 1.45),
        labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 12),
              Text('Pocket Harness 启动失败', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
