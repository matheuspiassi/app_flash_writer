import 'package:app_flash_writer/core/atualizador.dart';
import 'package:app_flash_writer/core/esp_client.dart';
import 'package:app_flash_writer/core/firmware.dart';
import 'package:app_flash_writer/core/wifi.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/simulador_esp.dart';
import 'apoio.dart';

void main() {
  late SimuladorEsp sim;
  late WifiFalso wifi;
  var perguntas = 0;

  Future<Atualizador> criar(SimuladorEsp s,
      {String senha = 'teste123',
      bool aceitar = true,
      Firmware? firmware,
      WifiFalso? w}) async {
    sim = s;
    wifi = w ?? WifiFalso();
    perguntas = 0;
    await sim.iniciar();
    addTearDown(sim.parar);
    final a = Atualizador(
      wifi: wifi,
      esp: EspClient(usuario: 'teste', senha: senha, base: sim.url),
      firmware: firmware ?? firmwareTeste(),
      rede: const RedeWifi('CANHAO-TESTE'),
      senhaWifi: '',
      esperaReinicio: Duration.zero,
      intervalo: const Duration(milliseconds: 10),
    );
    a.addListener(() {
      if (a.etapa != Etapa.confirmar) return;
      perguntas++;
      a.decidir(aceitar);
    });
    return a;
  }

  test('atualiza e confirma a nova versão', () async {
    final a = await criar(SimuladorEsp());
    final etapas = <Etapa>{};
    var ultimo = 0.0;
    a.addListener(() {
      etapas.add(a.etapa);
      expect(a.progresso, greaterThanOrEqualTo(ultimo));
      ultimo = a.progresso;
    });
    await a.iniciar();
    expect(a.etapa, Etapa.sucesso);
    expect(sim.recebido, a.firmware.bytes);
    expect(etapas, [
      Etapa.conectando,
      Etapa.verificando,
      Etapa.confirmar,
      Etapa.enviando,
      Etapa.reiniciando,
      Etapa.sucesso,
    ]);
    expect(ultimo, 1);
    expect(perguntas, 1);
    expect(a.versaoAnterior, 'v0.0.1');
    expect(a.versaoFinal, 'v0.0.2');
    expect(wifi.telaLigada, isFalse);
  });

  test('senha errada não envia nada', () async {
    final a = await criar(SimuladorEsp(), senha: 'errada');
    await a.iniciar();
    expect(a.etapa, Etapa.erro);
    expect('${a.falha}', contains('senha'));
    expect(sim.recebido, isNull);
  });

  test('ESP que recusa mostra erro', () async {
    final a = await criar(SimuladorEsp(modo: Modo.semEspaco));
    await a.iniciar();
    expect('${a.falha}', contains('recusou'));
  });

  test('queda no envio mostra erro e permite repetir', () async {
    final a = await criar(SimuladorEsp(modo: Modo.quedaNoEnvio));
    await a.iniciar();
    expect(a.etapa, Etapa.erro);
    expect('${a.falha}', contains('caiu'));
  });

  test('reinício sem resposta é confirmado pela versão', () async {
    final a = await criar(SimuladorEsp(modo: Modo.semResposta));
    await a.iniciar();
    expect(a.etapa, Etapa.sucesso);
  });

  test('mesma versão e sem resposta não vira sucesso', () async {
    final a =
        await criar(SimuladorEsp(modo: Modo.semResposta, versao: 'v0.0.2'));
    await a.iniciar();
    expect(a.etapa, Etapa.semConfirmacao);
  });

  test('ESP que não volta fica sem confirmação', () async {
    final a = await criar(SimuladorEsp(modo: Modo.naoVolta));
    await a.iniciar();
    expect(a.etapa, Etapa.semConfirmacao);
  });

  test('confirma depois que o usuário religa o Wi-Fi da ESP', () async {
    final a = await criar(SimuladorEsp(), w: WifiFalso(maxConexoes: 1));
    await a.iniciar();
    expect(a.etapa, Etapa.semConfirmacao);
    wifi.maxConexoes = null;
    await a.confirmarDeNovo();
    expect(a.etapa, Etapa.sucesso);
  });

  test('volta à versão antiga é erro', () async {
    final a = await criar(SimuladorEsp(modo: Modo.versaoAntiga));
    await a.iniciar();
    expect('${a.falha}', contains('não foi aplicada'));
  });

  test('cancelar não envia nada', () async {
    final a = await criar(SimuladorEsp(), aceitar: false);
    await a.iniciar();
    expect(perguntas, 1);
    expect(a.etapa, Etapa.cancelado);
    expect(sim.recebido, isNull);
  });

  test('arquivo sem versão identificada confia na resposta da ESP', () async {
    final a = await criar(SimuladorEsp(), firmware: firmwareTeste(versao: null));
    await a.iniciar();
    expect(a.etapa, Etapa.sucesso);
    expect(a.versaoFinal, 'v0.0.2');
  });

  test('sair da tela durante a pergunta não envia nada', () async {
    sim = SimuladorEsp();
    await sim.iniciar();
    addTearDown(sim.parar);
    final a = Atualizador(
        wifi: WifiFalso(),
        esp: EspClient(usuario: 'teste', senha: 'teste123', base: sim.url),
        firmware: firmwareTeste(),
        rede: const RedeWifi('CANHAO-SMARTONE'),
        senhaWifi: '');
    a.addListener(() {
      if (a.etapa == Etapa.confirmar) Future(a.dispose);
    });
    await a.iniciar();
    expect(sim.recebido, isNull);
  });

  test('falha automática oferece conexão manual, que funciona', () async {
    final a = await criar(SimuladorEsp(),
        w: WifiFalso(falhaAoConectar: const Falha('x', conexaoManual: true)));
    await a.iniciar();
    expect(a.falha!.conexaoManual, isTrue);
    await a.iniciar(manual: true);
    expect(a.etapa, Etapa.sucesso);
  });
}
