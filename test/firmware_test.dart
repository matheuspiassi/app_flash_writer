import 'dart:io';
import 'dart:typed_data';

import 'package:app_flash_writer/core/biblioteca.dart';
import 'package:app_flash_writer/core/firmware.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apoio.dart';

Matcher recusa(String trecho) =>
    throwsA(isA<Falha>().having((f) => f.mensagem, 'mensagem', contains(trecho)));

void main() {
  test('compara versões nos formatos dos equipamentos', () {
    expect(Versao.maisNova('0.0.10', 'v0.0.9'), isTrue);
    expect(Versao.maisNova('v1.2.0', '1.2.0'), isFalse);
    expect(Versao.maisNova('v0.2', 'v0.1b'), isTrue);
    expect(Versao.maisNova('abc', 'v1.0.0'), isFalse);
    expect(Versao.mesma('v0.0.2', ' 0.0.2'), isTrue);
    expect(Versao.mesma('v0.1b', 'v0.1'), isFalse);
  });

  group('análise do arquivo', () {
    String? versao(List<String> t) =>
        Firmware.analisar('x', binario(textos: ['/ota/update', ...t])).versao;

    test('acha a versão só quando não há dúvida', () {
      expect(versao(['v0.0.2']), 'v0.0.2');
      expect(versao(['v0.1b']), 'v0.1b');
      expect(versao(['Reservatorio 1.0.0 (Dec 21 2026 17:45:57)']),
          'Reservatorio 1.0.0 (Dec 21 2026 17:45:57)');
      expect(versao(['v1.0.0', 'v2.0.0']), isNull);
      expect(versao(['192.168.4.1', 'arduino']), isNull);
    });

    test('combina só com a rede do equipamento', () {
      final canhao = firmwareTeste(rede: 'CANHAO-%u');
      expect(canhao.combina('CANHAO-12'), isTrue);
      expect(canhao.combina('CANHAO-SMARTONE'), isFalse);
      expect(canhao.combina('CASA'), isFalse);
      final pivo = firmwareTeste(rede: 'Pivo_');
      expect(pivo.combina('Pivo_3'), isTrue);
      expect(pivo.combina('Gateway_Pivo_3'), isFalse);
      expect(firmwareTeste().combina('CANHAO-SMARTONE'), isTrue);
      expect(firmwareTeste().combina('12345678'), isFalse);
    });

    test('recusa arquivo errado, cortado, alterado ou sem OTA', () {
      final b = binario();
      expect(() => Firmware.analisar('foto.jpg', Uint8List(5000)),
          recusa('não é um firmware'));
      expect(() => Firmware.analisar('x', Uint8List(0)),
          recusa('não é um firmware'));
      expect(() => Firmware.analisar('x', Uint8List.sublistView(b, 0, 200000)),
          recusa('incompleto ou corrompido'));
      expect(
          () => Firmware.analisar('x', Uint8List.fromList(b)..[9000] ^= 1),
          recusa('incompleto ou corrompido'));
      expect(() => Firmware.analisar('x', binario(textos: ['v1.0.0'])),
          recusa('não tem atualização por Wi-Fi'));
    });

    // Usa os firmwares compilados nas pastas vizinhas, se existirem.
    final reais = {
      '../emb_canhao_satelital': ('CANHAO-SMARTONE', 'CANHAO-12'),
      '../CANHAO_VLB5_GN03D': ('CANHAO-12', 'CANHAO-SMARTONE'),
      '../emb_controle_pivo': ('Pivo_3', 'Gateway_Pivo_3'),
      '../emb_gateway_pivo': ('Gateway_Pivo_3', 'Pivo_3'),
    };
    for (final MapEntry(key: pasta, value: (certa, errada))
        in reais.entries) {
      final f = File('$pasta/.pio/build/esp32dev/firmware.bin');
      test('firmware real: $pasta', () {
        final fw = Firmware.analisar('f', f.readAsBytesSync());
        // O número muda a cada compilação; confira só o formato.
        expect(fw.versao, matches(r'^v\d+\.\d+\.\d+$'));
        expect(fw.combina(certa), isTrue);
        expect(fw.combina(errada), isFalse);
      }, skip: f.existsSync() ? false : 'não compilado neste computador');
    }
  });

  group('biblioteca', () {
    late Directory pasta;
    late Biblioteca b;
    setUp(() async {
      pasta = await Directory.systemTemp.createTemp('fw_teste');
      b = Biblioteca(Directory('${pasta.path}/firmwares'));
    });
    tearDown(() => pasta.delete(recursive: true));
    Future<List<String>> nomes() async =>
        [for (final f in await b.listar()) f.nome];

    test('guarda, renomeia, não duplica e exclui', () async {
      expect(await nomes(), isEmpty);
      final a = await b.adicionar('firmware.bin', binario());
      await b.adicionar('pivo.bin', binario(tamanho: 200000));
      expect(await nomes(), ['pivo.bin', 'firmware.bin']);
      await b.adicionar('firmware (1).bin', binario());
      expect(await nomes(), ['firmware (1).bin', 'pivo.bin']);
      await b.renomear(a.id, 'Canhão VLB5');
      expect(await nomes(), ['Canhão VLB5', 'pivo.bin']);
      await b.excluir(a.id);
      expect(await nomes(), ['pivo.bin']);
      expect(b.pasta.listSync(), hasLength(2), reason: 'apaga o .bin');
    });

    test('arquivo recusado não altera a lista', () async {
      await b.adicionar('bom.bin', binario());
      await expectLater(
          b.adicionar('ruim.bin', Uint8List(5000)), throwsA(isA<Falha>()));
      expect(await nomes(), ['bom.bin']);
    });

    test('arquivo salvo danificado some da lista', () async {
      final f = await b.adicionar('a.bin', binario());
      await File('${b.pasta.path}/${f.id}.bin').writeAsBytes([1, 2]);
      expect(await nomes(), isEmpty);
    });
  });
}
