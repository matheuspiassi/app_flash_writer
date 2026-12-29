import 'package:flutter/services.dart';

import 'firmware.dart';

class RedeWifi {
  const RedeWifi(this.ssid, {this.bssid, this.sinal = -100});
  final String ssid;
  final String? bssid;
  final int sinal;
}

abstract class Wifi {
  Future<List<RedeWifi>> listar();
  Future<void> conectar(RedeWifi rede, String senha,
      {Duration limite = const Duration(seconds: 60)});
  Future<bool> usarWifiAtual();
  Future<void> desconectar();
  Future<void> abrirConfiguracoes();
  Future<void> abrirLocalizacao();
  Future<void> manterTelaLigada(bool ligada);
}

class WifiDesligado extends Falha {
  const WifiDesligado() : super('Ligue o Wi-Fi do celular para buscar a ESP.');
}

class LocalizacaoDesligada extends Falha {
  const LocalizacaoDesligada()
      : super('Ligue a localização do celular. O Android exige isso para '
            'listar redes Wi-Fi.');
}

class WifiAndroid implements Wifi {
  static const _canal = MethodChannel('atualizador/wifi');

  Future<T?> _chamar<T>(String metodo, [Object? args]) async {
    try {
      return await _canal.invokeMethod<T>(metodo, args);
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'WIFI_DESLIGADO' => const WifiDesligado(),
        'LOCALIZACAO_DESLIGADA' => const LocalizacaoDesligada(),
        'PERMISSAO' => const Falha('Permita o acesso à localização e aos '
            'dispositivos próximos para listar as redes.'),
        'MANUAL' => const Falha('Neste Android, conecte pelas configurações.',
            conexaoManual: true),
        'NAO_CONECTOU' => const Falha(
            'Não foi possível conectar à rede da ESP. Confira a senha do '
            'Wi-Fi e se a rede está ligada.',
            conexaoManual: true),
        'CANCELADO' => const Falha('Conexão cancelada.'),
        _ => const Falha('O Wi-Fi do celular falhou. Tente de novo.',
            conexaoManual: true),
      };
    }
  }

  @override
  Future<List<RedeWifi>> listar() async {
    if (await _chamar<bool>('permissoes') != true) {
      throw const Falha('Permita o acesso à localização e aos dispositivos '
          'próximos para listar as redes.');
    }
    final lista = await _chamar<List<Object?>>('listar') ?? const [];
    final redes = <String, RedeWifi>{};
    for (final m in lista.cast<Map<Object?, Object?>>()) {
      final r = RedeWifi(m['ssid']! as String,
          bssid: m['bssid'] as String?, sinal: m['sinal']! as int);
      redes[r.bssid ?? r.ssid] = r;
    }
    return redes.values.toList()..sort((a, b) => b.sinal.compareTo(a.sinal));
  }

  @override
  Future<void> conectar(RedeWifi rede, String senha,
          {Duration limite = const Duration(seconds: 60)}) =>
      _chamar<bool>('conectar', {
        'ssid': rede.ssid,
        'bssid': rede.bssid,
        'senha': senha,
        'limiteMs': limite.inMilliseconds,
      });

  @override
  Future<bool> usarWifiAtual() async =>
      await _chamar<bool>('usarWifiAtual') ?? false;
  @override
  Future<void> desconectar() => _chamar<void>('desconectar');
  @override
  Future<void> abrirConfiguracoes() => _chamar<void>('abrirConfiguracoesWifi');
  @override
  Future<void> abrirLocalizacao() => _chamar<void>('abrirLocalizacao');
  @override
  Future<void> manterTelaLigada(bool ligada) =>
      _chamar<void>('manterTelaLigada', ligada);
}

/// Usado só com --dart-define=ESP_URL=..., para testar sem a placa.
class WifiSimulado implements Wifi {
  @override
  Future<List<RedeWifi>> listar() async =>
      const [RedeWifi('CANHAO-SMARTONE', sinal: -40)];
  @override
  Future<void> conectar(RedeWifi rede, String senha,
      {Duration limite = const Duration(seconds: 60)}) async {}
  @override
  Future<bool> usarWifiAtual() async => true;
  @override
  Future<void> desconectar() async {}
  @override
  Future<void> abrirConfiguracoes() async {}
  @override
  Future<void> abrirLocalizacao() async {}
  @override
  Future<void> manterTelaLigada(bool ligada) async {}
}
