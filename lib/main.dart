import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/ajustes.dart';
import 'core/biblioteca.dart';
import 'core/recebidos.dart';
import 'core/wifi.dart';
import 'ui/inicio.dart';

const _espUrl = String.fromEnvironment('ESP_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dados = await getApplicationSupportDirectory();
  runApp(
    AtualizadorApp(
      biblioteca: Biblioteca(Directory('${dados.path}/firmwares')),
      recebidos: RecebidosAndroid(),
      wifi: _espUrl.isEmpty ? WifiAndroid() : WifiSimulado(),
      cofre: CofreSeguro(),
      espUrl: _espUrl.isEmpty ? null : Uri.parse(_espUrl),
    ),
  );
}

class AtualizadorApp extends StatelessWidget {
  const AtualizadorApp({
    super.key,
    required this.biblioteca,
    required this.recebidos,
    required this.wifi,
    required this.cofre,
    this.espUrl,
  });

  final Biblioteca biblioteca;
  final Recebidos recebidos;
  final Wifi wifi;
  final CofreAjustes cofre;
  final Uri? espUrl;

  @override
  Widget build(BuildContext context) {
    ThemeData tema(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF00695C),
        brightness: b,
      ),
    );
    return MaterialApp(
      title: 'Atualizador RadCom',
      debugShowCheckedModeBanner: false,
      theme: tema(Brightness.light),
      darkTheme: tema(Brightness.dark),
      home: TelaInicio(
        biblioteca: biblioteca,
        recebidos: recebidos,
        wifi: wifi,
        cofre: cofre,
        espUrl: espUrl,
      ),
    );
  }
}
