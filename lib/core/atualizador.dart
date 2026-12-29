import 'dart:async';

import 'package:flutter/foundation.dart';

import 'esp_client.dart';
import 'firmware.dart';
import 'wifi.dart';

enum Etapa {
  conectando,
  verificando,
  confirmar,
  enviando,
  reiniciando,
  sucesso,
  semConfirmacao,
  cancelado,
  erro;

  bool get emAndamento => index <= reiniciando.index;
}

/// Executa a atualização inteira: conecta, lê a versão, espera o usuário
/// confirmar, envia e confere se a nova versão entrou.
class Atualizador extends ChangeNotifier {
  Atualizador({
    required this.wifi,
    required this.esp,
    required this.firmware,
    required this.rede,
    required this.senhaWifi,
    this.esperaReinicio = const Duration(seconds: 8),
    this.intervalo = const Duration(seconds: 3),
    this.tentativas = 4,
  });

  final Wifi wifi;
  final EspClient esp;
  final Firmware firmware;
  final RedeWifi rede;
  final String senhaWifi;

  final Duration esperaReinicio;
  final Duration intervalo;
  final int tentativas;

  Etapa etapa = Etapa.conectando;
  double progresso = 0;
  String? versaoAnterior;

  /// Versão lida depois da atualização.
  String? versaoFinal;
  Falha? falha;
  Completer<bool>? _decisao;
  bool _respostaOk = false;
  bool _ocupado = false;
  bool _descartado = false;

  /// Resposta do usuário na etapa [Etapa.confirmar].
  void decidir(bool atualizar) {
    final d = _decisao;
    _decisao = null;
    d?.complete(atualizar);
  }

  void _ir(Etapa e) {
    etapa = e;
    _avisar();
  }

  void _avisar() {
    if (!_descartado) notifyListeners();
  }

  @override
  void dispose() {
    _descartado = true;
    decidir(false);
    super.dispose();
  }

  /// [manual]: o usuário já conectou o celular pelas configurações.
  Future<void> iniciar({bool manual = false}) => _executar(() async {
        falha = null;
        progresso = 0;
        _respostaOk = false;
        versaoAnterior = versaoFinal = null;
        _ir(Etapa.conectando);
        await _conectar(manual);
        _ir(Etapa.verificando);
        versaoAnterior = await esp.versao();
        final decisao = _decisao = Completer<bool>();
        _ir(Etapa.confirmar);
        if (!await decisao.future) {
          _ir(Etapa.cancelado);
          return;
        }
        _ir(Etapa.enviando);
        _respostaOk = await esp.enviar(firmware, progresso: (p) {
          progresso = p;
          _avisar();
        });
        _ir(Etapa.reiniciando);
        await wifi.desconectar();
        await Future<void>.delayed(esperaReinicio);
        await _confirmar(manual: manual);
      });

  /// Nova tentativa de confirmar, depois de religar o Wi-Fi da ESP.
  Future<void> confirmarDeNovo({bool manual = false}) => _executar(() async {
        _ir(Etapa.reiniciando);
        await _confirmar(manual: manual);
      });

  Future<void> _conectar(bool manual) async {
    if (!manual) return wifi.conectar(rede, senhaWifi);
    if (!await wifi.usarWifiAtual()) {
      throw const Falha('O celular não está conectado a uma rede Wi-Fi.',
          conexaoManual: true);
    }
  }

  Future<void> _confirmar({required bool manual}) async {
    String? atual;
    try {
      await _conectar(manual);
      for (var i = 0; i < tentativas && atual == null; i++) {
        if (i > 0) await Future<void>.delayed(intervalo);
        try {
          atual = await esp.versao();
        } on Falha {
          // A ESP ainda pode estar iniciando.
        }
      }
    } on Falha {
      // A rede não voltou sozinha.
    }
    if (atual == null) return _ir(Etapa.semConfirmacao);
    versaoFinal = atual;
    final nova = firmware.versao;
    if (nova != null && !Versao.mesma(atual, nova)) {
      throw Falha('A ESP voltou com a versão $atual, e não com a $nova. A '
          'atualização não foi aplicada.');
    }
    // Mesma versão de antes e sem resposta ao envio: não prova nada.
    final mudou = !Versao.mesma(versaoAnterior ?? '', atual);
    _ir(_respostaOk || mudou ? Etapa.sucesso : Etapa.semConfirmacao);
  }

  Future<void> _executar(Future<void> Function() acao) async {
    if (_ocupado) return;
    _ocupado = true;
    try {
      await wifi.manterTelaLigada(true);
      await acao();
    } on Falha catch (e) {
      falha = e;
      _ir(Etapa.erro);
    } catch (_) {
      falha = const Falha('Ocorreu um erro inesperado. Tente de novo.');
      _ir(Etapa.erro);
    } finally {
      _ocupado = false;
      try {
        await wifi.desconectar();
        await wifi.manterTelaLigada(false);
      } on Falha {
        // Nada a fazer: a tela de resultado já foi definida.
      }
    }
  }
}
