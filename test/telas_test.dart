import 'dart:io';
import 'dart:typed_data';

import 'package:app_flash_writer/core/ajustes.dart';
import 'package:app_flash_writer/core/biblioteca.dart';
import 'package:app_flash_writer/core/firmware.dart';
import 'package:app_flash_writer/core/recebidos.dart';
import 'package:app_flash_writer/core/wifi.dart';
import 'package:app_flash_writer/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'apoio.dart';

class BibliotecaFalsa extends Biblioteca {
  BibliotecaFalsa([List<Firmware> iniciais = const []])
      : lista = [...iniciais],
        super(Directory('nao-usada'));
  List<Firmware> lista;
  @override
  Future<List<Firmware>> listar() async => lista;
  @override
  Future<Firmware> adicionar(String nome, Uint8List bytes) async {
    final f = Firmware.analisar(nome, bytes);
    lista = [f, ...lista];
    return f;
  }

  @override
  Future<void> renomear(String id, String nome) async => lista = [
        for (final f in lista) f.id == id ? f.comNome(nome) : f
      ];
  @override
  Future<void> excluir(String id) async =>
      lista = [...lista.where((f) => f.id != id)];
}

class RecebidosFalsos implements Recebidos {
  (String, Uint8List)? pendente;
  late void Function() avisar;
  @override
  void ouvir(void Function() aoChegar) => avisar = aoChegar;
  @override
  Future<(String, Uint8List)?> pegar() async {
    final p = pendente;
    pendente = null;
    return p;
  }

  @override
  Future<void> selecionar() async {
    pendente = ('escolhido.bin', binario());
    avisar();
  }
}

class CofreFalso implements CofreAjustes {
  final salvos = <String, Ajustes>{};
  @override
  Future<Ajustes?> ler(String raiz) async => salvos[raiz];
  @override
  Future<Ajustes> sugestao() async => salvos.values.lastOrNull ?? const Ajustes();
  @override
  Future<void> salvar(String raiz, Ajustes a) async => salvos[raiz] = a;
}

void main() {
  late RecebidosFalsos recebidos;
  late CofreFalso cofre;
  setUp(() {
    recebidos = RecebidosFalsos();
    cofre = CofreFalso();
  });

  Future<void> abrir(WidgetTester t,
      {List<Firmware> firmwares = const [],
      List<RedeWifi> redes = const []}) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(AtualizadorApp(
        biblioteca: BibliotecaFalsa(firmwares),
        recebidos: recebidos,
        wifi: WifiFalso(redes: redes),
        cofre: cofre));
    await t.pumpAndSettle();
  }

  testWidgets('sem firmware explica como compartilhar', (t) async {
    await abrir(t, redes: const [RedeWifi('CANHAO-SMARTONE')]);
    expect(find.textContaining('No WhatsApp'), findsOneWidget);
    expect(find.text('Escolha um firmware primeiro.'), findsOneWidget);
    expect(find.text('Conectar'), findsNothing);
  });

  testWidgets('aberto pelo WhatsApp já mostra o arquivo e a rede certa',
      (t) async {
    recebidos.pendente = ('firmware_v2.bin', binario());
    await abrir(t, redes: const [
      RedeWifi('CASA', sinal: -30),
      RedeWifi('CANHAO-SMARTONE'),
    ]);
    expect(find.text('firmware_v2.bin'), findsOneWidget);
    expect(find.text('Versão v0.0.2 • 0,29 MB'), findsOneWidget);
    expect(find.text('Conectar'), findsOneWidget);
    expect(find.text('CANHAO-SMARTONE'), findsOneWidget);
    expect(find.text('Outras redes (1)'), findsOneWidget);
  });

  testWidgets('arquivo novo com o app aberto passa a ser o escolhido',
      (t) async {
    await abrir(t,
        firmwares: [firmwareTeste(nome: 'antigo.bin', versao: 'v0.0.1')]);
    await t.tap(find.text('Selecionar arquivo'));
    await t.pumpAndSettle();
    final novo = t.widget<ListTile>(
        find.ancestor(of: find.text('escolhido.bin'), matching: find.byType(ListTile)));
    expect(novo.selected, isTrue);
    expect(find.text('antigo.bin'), findsOneWidget);
  });

  testWidgets('arquivo inválido mostra o motivo', (t) async {
    recebidos.pendente = ('foto.jpg', Uint8List(5000));
    await abrir(t);
    expect(find.text('Arquivo recusado'), findsOneWidget);
    expect(find.textContaining('não é um firmware'), findsOneWidget);
  });

  testWidgets('rede de outro equipamento pede confirmação', (t) async {
    await abrir(t,
        firmwares: [firmwareTeste()], redes: const [RedeWifi('Pivo_3')]);
    await t.tap(find.text('Outras redes (1)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pivo_3'));
    await t.pumpAndSettle();
    expect(find.textContaining('não parece ser da rede Pivo_3'), findsOneWidget);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(find.text('Acesso ao equipamento'), findsNothing);
  });

  testWidgets('acesso é salvo por tipo e sugerido no próximo', (t) async {
    await abrir(t,
        firmwares: [firmwareTeste(rede: 'CANHAO-%u')],
        redes: const [RedeWifi('CANHAO-12')]);
    await t.tap(find.byTooltip('Acesso de CANHAO-12'));
    await t.pumpAndSettle();
    await t.tap(find.text('Salvar'));
    await t.pumpAndSettle();
    expect(find.text('Preencha este campo'), findsNWidgets(2));
    await t.enterText(find.byType(TextFormField).at(0), '12345678');
    await t.enterText(find.byType(TextFormField).at(1), 'teste');
    await t.enterText(find.byType(TextFormField).at(2), 'teste123');
    await t.ensureVisible(find.text('Salvar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Salvar'));
    await t.pumpAndSettle();
    expect(cofre.salvos.keys, ['CANHAO-']);
    expect((await cofre.sugestao()).usuario, 'teste');
  });

  testWidgets('renomeia e exclui', (t) async {
    await abrir(t, firmwares: [firmwareTeste()]);
    await t.tap(find.byTooltip('Opções de firmware.bin'));
    await t.pumpAndSettle();
    await t.tap(find.text('Renomear'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'Canhão VLB5');
    await t.tap(find.text('Salvar'));
    await t.pumpAndSettle();
    expect(find.text('Canhão VLB5'), findsOneWidget);
    await t.tap(find.byTooltip('Opções de Canhão VLB5'));
    await t.pumpAndSettle();
    await t.tap(find.text('Excluir'));
    await t.pumpAndSettle();
    await t.tap(find.text('Excluir'));
    await t.pumpAndSettle();
    expect(find.text('Canhão VLB5'), findsNothing);
  });
}
