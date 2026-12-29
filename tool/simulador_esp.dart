// ESP falsa, com as mesmas rotas do firmware atual, para testar sem a placa.
// Uso: dart run tool/simulador_esp.dart [modo] [porta]
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

enum Modo {
  normal,
  semEspaco,
  quedaNoEnvio,
  semResposta,
  naoVolta,
  versaoAntiga,
}

class SimuladorEsp {
  SimuladorEsp({
    this.modo = Modo.normal,
    this.versao = 'v0.0.1',
    this.versaoNova = 'v0.0.2',
    this.usuario = 'teste',
    this.senha = 'teste123',
  });

  final Modo modo;
  String versao;
  final String versaoNova;
  final String usuario;
  final String senha;
  Uint8List? recebido;
  late HttpServer _http;
  bool _fora = false;

  Uri get url => Uri.parse('http://127.0.0.1:${_http.port}');

  Future<void> iniciar({int porta = 0, InternetAddress? endereco}) async {
    _http = await HttpServer.bind(
        endereco ?? InternetAddress.loopbackIPv4, porta);
    _http.listen((r) => _atender(r).catchError((Object _) {}));
  }

  Future<void> parar() => _http.close(force: true);

  Future<void> _derrubar(HttpRequest r) async =>
      (await r.response.detachSocket(writeHeaders: false)).destroy();

  Future<void> _atender(HttpRequest r) async {
    if (_fora) return _derrubar(r);
    final esperado =
        'Basic ${base64Encode(utf8.encode('$usuario:$senha'))}';
    if (r.headers.value('authorization') != esperado) {
      await r.drain<void>();
      return _responder(r, 401, 'Unauthorized');
    }
    if (r.method == 'GET' && r.uri.path == '/info') {
      return _responder(
          r,
          200,
          jsonEncode({
            'ip': '192.168.4.1',
            'fw_version': versao,
          }));
    }
    if (r.method == 'POST' && r.uri.path == '/ota/update') return _gravar(r);
    return _responder(r, 404, 'Not found');
  }

  Future<void> _gravar(HttpRequest r) async {
    final dados = BytesBuilder(copy: false);
    if (modo == Modo.quedaNoEnvio) {
      final corte = Completer<void>();
      late StreamSubscription<Uint8List> s;
      s = r.listen((b) {
        dados.add(b);
        if (dados.length > 20000 && !corte.isCompleted) corte.complete();
      }, onError: (Object _) {});
      await corte.future;
      await _derrubar(r);
      await s.cancel();
      return;
    }
    await for (final b in r) {
      dados.add(b);
    }
    recebido = _extrair(dados.takeBytes(),
        r.headers.contentType!.parameters['boundary']!);
    if (modo == Modo.semEspaco || recebido![0] != 0xE9) {
      return _responder(r, 500, 'Falhou! Veja o log serial.');
    }
    if (modo != Modo.versaoAntiga) versao = versaoNova;
    if (modo == Modo.naoVolta) _fora = true;
    if (modo == Modo.semResposta) return _derrubar(r);
    await _responder(r, 200, 'Atualização concluída! Reiniciando...');
  }

  static Uint8List _extrair(Uint8List corpo, String limitador) {
    final cabecalho = latin1.decode(corpo).indexOf('\r\n\r\n') + 4;
    final fim = corpo.length - '\r\n--$limitador--\r\n'.length;
    return Uint8List.sublistView(corpo, cabecalho, fim);
  }

  Future<void> _responder(HttpRequest r, int status, String texto) async {
    r.response
      ..statusCode = status
      ..headers.contentType = ContentType('text', 'plain', charset: 'utf-8')
      ..write(texto);
    await r.response.close();
  }
}

Future<void> main(List<String> args) async {
  final modo = args.isEmpty ? Modo.normal : Modo.values.byName(args[0]);
  final porta = args.length > 1 ? int.parse(args[1]) : 8080;
  final s = SimuladorEsp(modo: modo);
  await s.iniciar(porta: porta);
  stdout.writeln('Simulador (${modo.name}) em ${s.url} — '
      'usuário "${s.usuario}", senha "${s.senha}"');
}
