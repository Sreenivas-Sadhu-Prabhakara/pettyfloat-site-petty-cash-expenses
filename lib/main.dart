import 'package:flutter/material.dart';

import 'data/cash_file.dart';
import 'data/cash_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the device will not give the app a folder of its own, the book still
  // opens and still adds up - it just cannot be kept. The store reports that
  // and the dashboard shows it, rather than the app refusing to start.
  final file = await CashFile.open();
  final store = CashStore(file);
  await store.load();

  runApp(PettyFloatApp(store: store));
}

class PettyFloatApp extends StatefulWidget {
  const PettyFloatApp({required this.store, super.key});

  final CashStore store;

  @override
  State<PettyFloatApp> createState() => _PettyFloatAppState();
}

class _PettyFloatAppState extends State<PettyFloatApp> {
  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CashScope(
      notifier: widget.store,
      child: MaterialApp(
        title: 'PettyFloat',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const HomeScreen(),
      ),
    );
  }
}
