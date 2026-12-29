import 'dart:convert';
import 'dart:typed_data';

import 'package:app_flash_writer/core/firmware.dart';
import 'package:app_flash_writer/core/wifi.dart';
import 'package:crypto/crypto.dart';

/// Imagem falsa com a mesma estrutura conferida nos firmwares reais.
Uint8List binario({
  int tamanho = 300000,
  List<String> textos = const ['v0.0.2', 'CANHAO-SMARTONE', '/ota/update'],
}) {
  final b = Uint8List(tamanho);
  for (var i = 0; i < tamanho; i++) {
    b[i] = 0x80 | i * 31 % 127;
  }
  b[0] = 0xE9;
  b[23] = 1;
  b.setAll(500, latin1.encode('\u0000${textos.join('\u0000')}\u0000'));
  b.setAll(tamanho - 32,
      sha256.convert(Uint8List.sublistView(b, 0, tamanho - 32)).bytes);
  return b;
}

Firmware firmwareTeste(
        {String nome = 'firmware.bin',
        String? versao = 'v0.0.2',
        String rede = 'CANHAO-SMARTONE'}) =>
    Firmware.analisar(
        nome, binario(textos: [?versao, rede, '/ota/update']));

class WifiFalso extends WifiSimulado {
  WifiFalso({this.redes = const [], this.falhaAoConectar, this.maxConexoes});
  final List<RedeWifi> redes;
  final Falha? falhaAoConectar;

  /// Depois deste número de conexões, a rede "some".
  int? maxConexoes;
  int conexoes = 0;
  bool telaLigada = false;

  @override
  Future<List<RedeWifi>> listar() async => redes;

  @override
  Future<void> conectar(RedeWifi rede, String senha,
      {Duration limite = const Duration(seconds: 60)}) async {
    if (falhaAoConectar != null) throw falhaAoConectar!;
    if (maxConexoes != null && conexoes >= maxConexoes!) {
      throw const Falha('sumiu', conexaoManual: true);
    }
    conexoes++;
  }

  @override
  Future<void> manterTelaLigada(bool ligada) async => telaLigada = ligada;
}
