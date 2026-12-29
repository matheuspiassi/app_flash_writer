import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Erro com mensagem pronta para mostrar ao usuário.
class Falha implements Exception {
  const Falha(this.mensagem, {this.conexaoManual = false});
  final String mensagem;

  /// Indica que vale orientar a conexão pelas configurações do Android.
  final bool conexaoManual;

  @override
  String toString() => mensagem;
}

/// Parte numérica de uma versão: "v0.0.2", "v0.1b", "Reservatorio 1.0.0 (...)".
class Versao implements Comparable<Versao> {
  const Versao(this.partes, [this.sufixo = '']);
  final List<int> partes;
  final String sufixo;

  static Versao? tentar(String texto) {
    final m = RegExp(r'(\d{1,9}(?:\.\d{1,9})+)([A-Za-z][A-Za-z0-9]*)?')
        .firstMatch(texto);
    if (m == null) return null;
    return Versao(m[1]!.split('.').map(int.parse).toList(), m[2] ?? '');
  }

  @override
  int compareTo(Versao outra) {
    final n = partes.length > outra.partes.length
        ? partes.length
        : outra.partes.length;
    for (var i = 0; i < n; i++) {
      final a = i < partes.length ? partes[i] : 0;
      final b = i < outra.partes.length ? outra.partes[i] : 0;
      if (a != b) return a.compareTo(b);
    }
    return sufixo.compareTo(outra.sufixo);
  }

  /// Compara o texto que a ESP informa com o do firmware.
  static bool mesma(String a, String b) => _limpa(a) == _limpa(b);

  static String _limpa(String t) =>
      t.trim().replaceFirst(RegExp(r'^[vV](?=\d)'), '');

  /// True só quando dá para afirmar que [a] vem depois de [b].
  static bool maisNova(String a, String b) {
    final x = tentar(a), y = tentar(b);
    if (x == null || y == null) return false;
    return x.compareTo(y) > 0;
  }
}

/// "CANHAO-12" vira "CANHAO-": a parte igual em equipamentos do mesmo modelo.
String raizDaRede(String ssid) => ssid.replaceFirst(RegExp(r'\d+$'), '');

/// Um .bin já conferido. Tudo o que o app sabe dele sai do próprio arquivo.
class Firmware {
  const Firmware._(this.nome, this.bytes, this.id, this.versao, this._textos);

  final String nome;
  final Uint8List bytes;

  /// SHA-256 do arquivo.
  final String id;

  /// Versão gravada no arquivo, ou null se não deu para ter certeza.
  final String? versao;
  final Set<String> _textos;

  static const tamanhoMaximo = 4 * 1024 * 1024;

  /// Recusa o que não for um firmware completo e com atualização por Wi-Fi.
  factory Firmware.analisar(String nome, Uint8List b) {
    // 0xE9 = imagem da Espressif.
    if (b.length < 1024 || b[0] != 0xE9) {
      throw const Falha('Este arquivo não é um firmware de ESP32. Envie o '
          'firmware.bin gerado pelo PlatformIO.');
    }
    if (b.length > tamanhoMaximo) {
      throw const Falha('O arquivo é grande demais para uma ESP32.');
    }
    // Byte 23 = 1: os últimos 32 bytes são o SHA-256 de todo o resto.
    final resumo = sha256.convert(Uint8List.sublistView(b, 0, b.length - 32));
    if (b[23] != 1 || !_iguais(resumo.bytes, b, b.length - 32)) {
      throw const Falha('O arquivo está incompleto ou corrompido. Peça para '
          'enviarem de novo, como documento.');
    }
    final textos = {
      for (final m in RegExp(r'\x00([\x20-\x7e]{3,120})(?=\x00)')
          .allMatches(latin1.decode(b)))
        m[1]!
    };
    if (!textos.contains('/ota/update')) {
      throw const Falha('Este firmware não tem atualização por Wi-Fi. Se fosse '
          'gravado, o equipamento só poderia ser atualizado por cabo.');
    }
    return Firmware._(
        nome, b, '${sha256.convert(b)}', _acharVersao(textos), textos);
  }

  Firmware comNome(String novo) =>
      Firmware._(novo, bytes, id, versao, _textos);

  /// A rede aparece dentro do firmware que a cria: "CANHAO-%u", "Pivo_".
  bool combina(String ssid) {
    final raiz = raizDaRede(ssid);
    if (raiz.length < 3) return false;
    return _textos.contains(ssid) ||
        _textos.any((t) => t == raiz || t.startsWith('$raiz%'));
  }

  static String? _acharVersao(Set<String> textos) {
    final padrao = RegExp(r'^([vV]\d+(\.\d+)+[A-Za-z0-9]*'
        r'|[A-Za-z_][A-Za-z_ -]* v?\d+\.\d+\.\d+ \(.+\))$');
    final achadas = textos.where(padrao.hasMatch).toList();
    return achadas.length == 1 ? achadas.single : null;
  }

  static bool _iguais(List<int> a, Uint8List b, int inicio) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[inicio + i]) return false;
    }
    return true;
  }
}
