import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/atualizador.dart';
import '../core/firmware.dart';

String descreverVersao(Firmware f) =>
    f.versao == null ? 'Versão não identificada' : 'Versão ${f.versao}';

String tamanho(Firmware f) =>
    '${(f.bytes.length / (1024 * 1024)).toStringAsFixed(2).replaceAll('.', ',')}'
    ' MB';

class TelaAtualizacao extends StatefulWidget {
  const TelaAtualizacao({super.key, required this.criar});
  final Atualizador Function() criar;

  @override
  State<TelaAtualizacao> createState() => _TelaAtualizacaoState();
}

class _TelaAtualizacaoState extends State<TelaAtualizacao> {
  late final Atualizador _a = widget.criar();

  @override
  void initState() {
    super.initState();
    unawaited(_a.iniciar());
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _a,
        builder: (context, _) => PopScope(
          canPop: !_a.etapa.emAndamento,
          child: Scaffold(
            appBar: AppBar(
                title: Text(_a.rede.ssid),
                automaticallyImplyLeading: !_a.etapa.emAndamento),
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                      children: _a.etapa == Etapa.confirmar
                          ? _confirmacao(context)
                          : _andamento(context)),
                ),
              ),
            ),
          ),
        ),
      );

  List<Widget> _confirmacao(BuildContext context) {
    final f = _a.firmware, atual = _a.versaoAnterior!, nova = f.versao;
    final aviso = nova == null
        ? 'O arquivo não informa a versão. Confira se é o firmware certo.'
        : Versao.mesma(atual, nova)
            ? 'O equipamento já está com esta versão.'
            : Versao.maisNova(atual, nova)
                ? 'O equipamento está com uma versão mais nova que a do '
                    'arquivo.'
                : null;
    Widget linha(String nome, String valor) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(nome)),
            Expanded(
                child: Text(valor,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );
    return [
      Icon(Icons.check_circle,
          size: 56, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 8),
      Text('Equipamento conectado',
          style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            linha('Equipamento', _a.rede.ssid),
            linha('Endereço', _a.esp.base.host),
            linha('Arquivo', f.nome),
            linha('Tamanho', tamanho(f)),
            const Divider(),
            linha('Versão atual', atual),
            linha('Nova versão', nova ?? 'não informada'),
          ]),
        ),
      ),
      if (aviso != null)
        Card(
          color: Theme.of(context).colorScheme.tertiaryContainer,
          child: ListTile(
              leading: const Icon(Icons.warning), title: Text(aviso)),
        ),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
            onPressed: () => _a.decidir(true),
            child: const Text('Atualizar dispositivo')),
      ),
      TextButton(
          onPressed: () => _a.decidir(false), child: const Text('Cancelar')),
    ];
  }

  List<Widget> _andamento(BuildContext context) {
    final (icone, titulo, texto) = switch (_a.etapa) {
      Etapa.conectando => (
          Icons.wifi_find,
          'Conectando ao equipamento',
          'Se o Android perguntar, toque em Conectar.'
        ),
      Etapa.verificando || Etapa.confirmar => (
          Icons.search,
          'Conferindo o equipamento',
          'Lendo a versão instalada.'
        ),
      Etapa.enviando => (
          Icons.upload,
          'Enviando ${(_a.progresso * 100).floor()}%',
          'Não desligue o equipamento nem feche o app.'
        ),
      Etapa.reiniciando => (
          Icons.restart_alt,
          'Confirmando a nova versão',
          'O equipamento está reiniciando. Se ele tiver botão de Wi-Fi, '
              'aperte-o para o app confirmar.'
        ),
      Etapa.sucesso => (
          Icons.check_circle,
          'Atualização concluída',
          'O equipamento está com a versão ${_a.versaoFinal}.'
        ),
      Etapa.semConfirmacao => (
          Icons.help,
          'Falta confirmar',
          'O firmware foi enviado, mas o app ainda não conseguiu confirmar a '
              'versão. Ligue o Wi-Fi do equipamento, espere alguns segundos e '
              'toque em Confirmar.'
        ),
      Etapa.cancelado => (
          Icons.cancel,
          'Atualização cancelada',
          'Nada foi alterado no equipamento.'
        ),
      Etapa.erro => (
          Icons.error,
          'Não foi possível atualizar',
          _a.falha?.mensagem ?? ''
        ),
    };
    return [
      Icon(icone, size: 72, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 16),
      Text(titulo,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text(texto, textAlign: TextAlign.center),
      const SizedBox(height: 24),
      if (_a.etapa.emAndamento)
        LinearProgressIndicator(
            value: _a.etapa == Etapa.enviando ? _a.progresso : null),
      if (_a.etapa == Etapa.semConfirmacao) ...[
        FilledButton(
            onPressed: _a.confirmarDeNovo, child: const Text('Confirmar')),
        TextButton(
            onPressed: _a.wifi.abrirConfiguracoes,
            child: const Text('Conectar pelas configurações')),
        TextButton(
            onPressed: () => _a.confirmarDeNovo(manual: true),
            child: const Text('Já conectei, confirmar')),
      ],
      if (_a.etapa == Etapa.erro) ...[
        FilledButton(
            onPressed: _a.iniciar, child: const Text('Tentar de novo')),
        if (_a.falha?.conexaoManual ?? false) ...[
          TextButton(
              onPressed: _a.wifi.abrirConfiguracoes,
              child: const Text('Conectar pelas configurações')),
          TextButton(
              onPressed: () => _a.iniciar(manual: true),
              child: const Text('Já conectei, continuar')),
        ],
      ],
      if (!_a.etapa.emAndamento)
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Voltar')),
    ];
  }
}
