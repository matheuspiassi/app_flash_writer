import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'firmware.dart';

/// Fala com o OTA que já existe no firmware (GET /info e POST /ota/update).
class EspClient {
  EspClient({
    required this.usuario,
    required this.senha,
    Uri? base,
    this.limite = const Duration(seconds: 8),
    this.limiteEnvio = const Duration(minutes: 4),
  }) : base = base ?? Uri.parse('http://192.168.4.1');

  final Uri base;
  final String usuario;
  final String senha;
  final Duration limite;
  final Duration limiteEnvio;

  String get _auth =>
      'Basic ${base64Encode(utf8.encode('$usuario:$senha'))}';

  HttpClient _http() => HttpClient()
    ..connectionTimeout = limite
    ..findProxy = (_) => 'DIRECT';

  static const _senhaErrada =
      Falha('Usuário ou senha de atualização incorretos. Volte e toque na engrenagem do equipamento para corrigir.');

  /// Versão que está rodando na ESP.
  Future<String> versao() async {
    final http = _http();
    try {
      return await () async {
        final req = await http.getUrl(base.resolve('/info'));
        req.followRedirects = false;
        req.headers.set(HttpHeaders.authorizationHeader, _auth);
        final resp = await req.close();
        final texto = await utf8.decodeStream(resp);
        if (resp.statusCode == 401) throw _senhaErrada;
        final Object? j = resp.statusCode == 200 ? jsonDecode(texto) : null;
        if (j is! Map || j['fw_version'] is! String) {
          throw const Falha('A rede conectada não parece ser da ESP.');
        }
        return j['fw_version'] as String;
      }()
          .timeout(limite);
    } on FormatException {
      throw const Falha('A ESP enviou uma resposta inválida.');
    } on IOException {
      throw const Falha('A ESP não respondeu. Chegue mais perto e aperte o '
          'botão de Wi-Fi do equipamento.');
    } on TimeoutException {
      throw const Falha('A ESP demorou demais para responder.');
    } finally {
      http.close(force: true);
    }
  }

  /// Retorna true se a ESP confirmou o recebimento e false se a conexão caiu
  /// depois do último byte: ela pode ter reiniciado antes de responder.
  Future<bool> enviar(Firmware fw, {void Function(double)? progresso}) async {
    final limitador = 'esp${Random().nextInt(1 << 32).toRadixString(16)}fim';
    final inicio = ascii.encode('--$limitador\r\n'
        'Content-Disposition: form-data; name="update"; '
        'filename="firmware.bin"\r\n'
        'Content-Type: application/octet-stream\r\n\r\n');
    final fim = ascii.encode('\r\n--$limitador--\r\n');
    final http = _http();
    var tudoEnviado = false;
    try {
      return await () async {
        final req = await http.postUrl(base.resolve('/ota/update'));
        req.headers.set(HttpHeaders.authorizationHeader, _auth);
        req.headers.set(HttpHeaders.contentTypeHeader,
            'multipart/form-data; boundary=$limitador');
        req.contentLength = inicio.length + fw.bytes.length + fim.length;
        req.add(inicio);
        const bloco = 4096;
        for (var i = 0; i < fw.bytes.length; i += bloco) {
          final ate = min(i + bloco, fw.bytes.length);
          req.add(Uint8List.sublistView(fw.bytes, i, ate));
          await req.flush();
          progresso?.call(ate / fw.bytes.length);
        }
        req.add(fim);
        await req.flush();
        tudoEnviado = true;
        final resp = await req.close();
        await resp.drain<void>();
        if (resp.statusCode == 401) throw _senhaErrada;
        if (resp.statusCode != 200) {
          throw const Falha('A ESP recusou o firmware. Ele pode ser grande demais '
              'ou de outro chip. A versão anterior foi mantida.');
        }
        return true;
      }()
          .timeout(limiteEnvio);
    } on IOException {
      if (tudoEnviado) return false;
      throw const Falha('A conexão com a ESP caiu durante o envio. A versão '
          'anterior foi mantida. Tente de novo.');
    } on TimeoutException {
      if (tudoEnviado) return false;
      throw const Falha('O envio demorou demais. Chegue mais perto da ESP e '
          'tente de novo.');
    } finally {
      http.close(force: true);
    }
  }
}
