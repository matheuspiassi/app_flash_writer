import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Senha do Wi-Fi e login de atualização de um tipo de equipamento.
class Ajustes {
  const Ajustes({
    this.senhaWifi = const String.fromEnvironment('WIFI_SENHA'),
    this.usuario = const String.fromEnvironment('OTA_USUARIO'),
    this.senha = const String.fromEnvironment('OTA_SENHA'),
  });

  final String senhaWifi;
  final String usuario;
  final String senha;
}

/// Um acesso por raiz de rede: "CANHAO-1" e "CANHAO-2" usam o mesmo.
abstract class CofreAjustes {
  Future<Ajustes?> ler(String raiz);

  /// O último acesso salvo, para não digitar tudo em cada equipamento.
  Future<Ajustes> sugestao();
  Future<void> salvar(String raiz, Ajustes a);
}

/// Guarda tudo no armazenamento cifrado do Android.
class CofreSeguro implements CofreAjustes {
  static const _cofre = FlutterSecureStorage();

  @override
  Future<Ajustes?> ler(String raiz) async {
    final v = await _cofre.readAll();
    final usuario = v['rede:$raiz:usuario'], senha = v['rede:$raiz:senha'];
    if (usuario == null || senha == null) return null;
    return Ajustes(
        senhaWifi: v['rede:$raiz:wifi'] ?? '', usuario: usuario, senha: senha);
  }

  @override
  Future<Ajustes> sugestao() async {
    final raiz = await _cofre.read(key: 'ultima');
    return (raiz == null ? null : await ler(raiz)) ?? const Ajustes();
  }

  @override
  Future<void> salvar(String raiz, Ajustes a) async {
    await _cofre.write(key: 'rede:$raiz:wifi', value: a.senhaWifi);
    await _cofre.write(key: 'rede:$raiz:usuario', value: a.usuario);
    await _cofre.write(key: 'rede:$raiz:senha', value: a.senha);
    await _cofre.write(key: 'ultima', value: raiz);
  }
}
