import 'dart:io';

import 'package:flutter/services.dart';

import 'firmware.dart';

/// Arquivos que chegam pelo Compartilhar do Android ou pelo seletor.
abstract class Recebidos {
  /// [aoChegar] avisa que há um arquivo (ou um erro) para [pegar].
  void ouvir(void Function() aoChegar);
  Future<void> selecionar();
  Future<(String, Uint8List)?> pegar();
}

class RecebidosAndroid implements Recebidos {
  static const _canal = MethodChannel('atualizador/arquivos');

  @override
  void ouvir(void Function() aoChegar) =>
      _canal.setMethodCallHandler((call) async {
        if (call.method == 'chegou') aoChegar();
      });

  @override
  Future<void> selecionar() async {
    try {
      await _canal.invokeMethod<void>('selecionar');
    } on PlatformException {
      throw const Falha('Não foi possível abrir os arquivos do celular.');
    }
  }

  @override
  Future<(String, Uint8List)?> pegar() async {
    try {
      final m = await _canal.invokeMapMethod<String, String>('pegar');
      if (m == null) return null;
      final f = File(m['caminho']!);
      final bytes = await f.readAsBytes();
      await f.delete();
      return (m['nome']!, bytes);
    } on PlatformException catch (e) {
      throw Falha(e.code == 'GRANDE'
          ? 'O arquivo é grande demais para uma ESP32.'
          : 'Não foi possível abrir o arquivo. Tente compartilhar de novo.');
    } on FileSystemException {
      throw const Falha('Não foi possível ler o arquivo recebido.');
    }
  }
}
