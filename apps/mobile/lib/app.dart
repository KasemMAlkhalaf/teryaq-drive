import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/session.dart';
import 'core/theme.dart';
import 'features/auth/welcome_screen.dart';
import 'features/map/home_screen.dart';
import 'features/trip/trip_store.dart';
import 'widgets/brand.dart';

class DriveApp extends StatefulWidget {
  const DriveApp({super.key, required this.session});

  final Session session;

  @override
  State<DriveApp> createState() => _DriveAppState();
}

class _DriveAppState extends State<DriveApp> {
  late final trips = TripStore(widget.session.api);

  @override
  void dispose() {
    trips.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SessionScope(
    session: widget.session,
    child: TripScope(
      store: trips,
      child: MaterialApp(
      title: 'ترياق درايف',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const _Root(),
      ),
    ),
  );
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    if (!s.ready) return const _Splash();
    return s.signedIn ? const HomeScreen() : const WelcomeScreen();
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: BrandColors.forest,
    body: Center(child: BrandMark(size: 96, white: true)),
  );
}
