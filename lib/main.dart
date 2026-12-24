import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app/home_page.dart';
import 'app/listener_controller.dart';
import 'app/microphone.dart';
import 'app/run_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final folder = await getApplicationSupportDirectory();
  final store = RunStore(File('${folder.path}/runs.json'));
  await store.load();
  runApp(
    CatchCounterApp(
      store: store,
      controller: ListenerController(PhoneMicrophone(), store),
    ),
  );
}

class CatchCounterApp extends StatelessWidget {
  const CatchCounterApp({
    super.key,
    required this.store,
    required this.controller,
  });

  final RunStore store;
  final ListenerController controller;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF00796B),
        brightness: brightness,
      ),
    );
    return MaterialApp(
      title: 'CatchCounter',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomePage(store: store, controller: controller),
    );
  }
}
