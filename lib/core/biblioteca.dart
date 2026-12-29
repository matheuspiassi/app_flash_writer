import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'firmware.dart';

/// Firmwares recebidos, guardados no celular para usar sem internet.
class Biblioteca {
  Biblioteca(this.pasta);
  final Directory pasta;

  File get _lista => File('${pasta.path}/lista.json');
  File _bin(String id) => File('${pasta.path}/$id.bin');

  /// O mais recente primeiro. Arquivos danificados ficam de fora.
  Future<List<Firmware>> listar() async {
    final saida = <Firmware>[];
    for (final (id, nome) in await _nomes()) {
      try {
        final f = Firmware.analisar(nome, await _bin(id).readAsBytes());
        if (f.id == id) saida.add(f);
      } catch (_) {
        // Será apagado na próxima gravação da lista.
      }
    }
    return saida;
  }

  /// Confere e guarda. Receber o mesmo arquivo de novo não duplica.
  Future<Firmware> adicionar(String nome, Uint8List bytes) async {
    final f = Firmware.analisar(nome, bytes);
    await _salvar(() async {
      await _gravar(_bin(f.id), bytes);
      return [
        f,
        for (final x in await listar())
          if (x.id != f.id) x
      ];
    });
    return f;
  }

  Future<void> renomear(String id, String nome) => _salvar(() async => [
        for (final f in await listar()) f.id == id ? f.comNome(nome) : f
      ]);

  Future<void> excluir(String id) => _salvar(() async => [
        for (final f in await listar())
          if (f.id != id) f
      ]);

  Future<List<(String, String)>> _nomes() async {
    try {
      if (!await _lista.exists()) return const [];
      return [
        for (final x in jsonDecode(await _lista.readAsString()) as List)
          (x['id'] as String, x['nome'] as String)
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _salvar(Future<List<Firmware>> Function() nova) async {
    try {
      await pasta.create(recursive: true);
      final lista = await nova();
      await _gravar(
          _lista,
          utf8.encode(jsonEncode([
            for (final f in lista) {'id': f.id, 'nome': f.nome}
          ])));
      final usados = {
        _lista.uri,
        for (final f in lista) _bin(f.id).uri,
      };
      await for (final f in pasta.list()) {
        if (f is File && !usados.contains(File(f.path).uri)) await f.delete();
      }
    } on FileSystemException {
      throw const Falha('Não foi possível salvar no celular. Confira o espaço '
          'livre.');
    }
  }

  Future<void> _gravar(File destino, List<int> bytes) async {
    final tmp = File('${destino.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(destino.path);
  }
}
