import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/ajustes.dart';
import '../core/atualizador.dart';
import '../core/biblioteca.dart';
import '../core/esp_client.dart';
import '../core/firmware.dart';
import '../core/recebidos.dart';
import '../core/wifi.dart';
import 'ajustes.dart';
import 'atualizacao.dart';

class TelaInicio extends StatefulWidget {
  const TelaInicio({
    super.key,
    required this.biblioteca,
    required this.recebidos,
    required this.wifi,
    required this.cofre,
    this.espUrl,
  });

  final Biblioteca biblioteca;
  final Recebidos recebidos;
  final Wifi wifi;
  final CofreAjustes cofre;
  final Uri? espUrl;

  @override
  State<TelaInicio> createState() => _TelaInicioState();
}

class _TelaInicioState extends State<TelaInicio> {
  List<Firmware>? _firmwares;
  String? _escolhido;
  String? _erroArquivo;
  List<RedeWifi>? _redes;
  Falha? _erroRedes;
  bool _buscando = false;

  Firmware? get _firmware =>
      _firmwares?.where((f) => f.id == _escolhido).firstOrNull;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    await _lerFirmwares();
    widget.recebidos.ouvir(_receber);
    await _receber();
    await _buscarRedes();
  }

  Future<void> _lerFirmwares({String? escolher}) async {
    final lista = await widget.biblioteca.listar();
    if (!mounted) return;
    setState(() {
      _firmwares = lista;
      _escolhido = escolher ?? _firmware?.id ?? lista.firstOrNull?.id;
    });
  }

  /// Busca o arquivo que veio do WhatsApp ou do seletor.
  Future<void> _receber() async {
    try {
      final r = await widget.recebidos.pegar();
      if (r == null) return;
      final f = await widget.biblioteca.adicionar(r.$1, r.$2);
      if (mounted) setState(() => _erroArquivo = null);
      await _lerFirmwares(escolher: f.id);
      _avisar('${f.nome} recebido e conferido.');
    } on Falha catch (e) {
      if (mounted) setState(() => _erroArquivo = e.mensagem);
    }
  }

  void _avisar(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _tentar(Future<void> Function() acao) async {
    try {
      await acao();
    } on Falha catch (e) {
      _avisar(e.mensagem);
    }
  }

  Future<void> _buscarRedes() async {
    if (_buscando || !mounted) return;
    setState(() {
      _buscando = true;
      _erroRedes = null;
    });
    List<RedeWifi>? redes;
    Falha? erro;
    try {
      redes = await widget.wifi.listar();
    } on Falha catch (e) {
      erro = e;
    }
    if (!mounted) return;
    setState(() {
      _buscando = false;
      _redes = redes;
      _erroRedes = erro;
    });
  }

  Future<bool> _perguntar(String titulo, String texto, String sim) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(sim),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _renomear(Firmware f) async {
    var nome = f.nome;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nome do firmware'),
        content: TextFormField(
          initialValue: f.nome,
          autofocus: true,
          maxLength: 60,
          onChanged: (v) => nome = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (ok != true || nome.trim().isEmpty) return;
    await _tentar(() => widget.biblioteca.renomear(f.id, nome.trim()));
    await _lerFirmwares();
  }

  Future<void> _excluir(Firmware f) async {
    if (!await _perguntar(
      'Excluir do app?',
      '${f.nome} será apagado deste app.',
      'Excluir',
    )) {
      return;
    }
    await _tentar(() => widget.biblioteca.excluir(f.id));
    await _lerFirmwares();
  }

  Future<Ajustes?> _abrirAjustes(String raiz) async {
    Ajustes atuais;
    try {
      atuais = await widget.cofre.ler(raiz) ?? await widget.cofre.sugestao();
    } catch (_) {
      atuais = const Ajustes();
    }
    if (!mounted) return null;
    return Navigator.of(context).push<Ajustes>(
      MaterialPageRoute(
        builder: (_) =>
            TelaAjustes(raiz: raiz, atuais: atuais, cofre: widget.cofre),
      ),
    );
  }

  Future<void> _atualizar(RedeWifi rede, Firmware f) async {
    if (!f.combina(rede.ssid) &&
        !await _perguntar(
          'Este firmware é deste equipamento?',
          '${f.nome} não parece ser da rede ${rede.ssid}. O firmware errado '
              'pode parar o equipamento.',
          'Continuar',
        )) {
      return;
    }
    final raiz = raizDaRede(rede.ssid);
    Ajustes? ajustes;
    try {
      ajustes = await widget.cofre.ler(raiz);
    } catch (_) {
      _avisar('Não foi possível ler o acesso salvo.');
    }
    ajustes ??= await _abrirAjustes(raiz);
    final acesso = ajustes;
    if (acesso == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TelaAtualizacao(
          criar: () => Atualizador(
            wifi: widget.wifi,
            esp: EspClient(
              usuario: acesso.usuario,
              senha: acesso.senha,
              base: widget.espUrl,
            ),
            firmware: f,
            rede: rede,
            senhaWifi: acesso.senhaWifi,
          ),
        ),
      ),
    );
    await _buscarRedes();
  }

  @override
  Widget build(BuildContext context) {
    final titulo = Theme.of(context).textTheme.titleLarge;
    return Scaffold(
      appBar: AppBar(title: const Text('Atualizador RadCom')),
      body: RefreshIndicator(
        onRefresh: _buscarRedes,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Text('1. Firmware', style: titulo),
            const SizedBox(height: 8),
            ..._parteFirmware(context),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(child: Text('2. Equipamento', style: titulo)),
                TextButton.icon(
                  onPressed: _buscando ? null : _buscarRedes,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Buscar'),
                ),
              ],
            ),
            ..._parteEquipamento(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _parteFirmware(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return [
      if (_erroArquivo != null)
        Card(
          color: cores.errorContainer,
          child: ListTile(
            leading: const Icon(Icons.error),
            title: const Text('Arquivo recusado'),
            subtitle: Text(_erroArquivo!),
            trailing: IconButton(
              tooltip: 'Fechar',
              onPressed: () => setState(() => _erroArquivo = null),
              icon: const Icon(Icons.close),
            ),
          ),
        ),
      if (_firmwares == null) const LinearProgressIndicator(),
      for (final f in _firmwares ?? const <Firmware>[])
        Card(
          child: ListTile(
            selected: f.id == _escolhido,
            leading: Icon(
              f.id == _escolhido
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            title: Text(f.nome),
            subtitle: Text('${descreverVersao(f)} • ${tamanho(f)}'),
            onTap: () => setState(() => _escolhido = f.id),
            trailing: PopupMenuButton<Future<void> Function(Firmware)>(
              tooltip: 'Opções de ${f.nome}',
              onSelected: (acao) => acao(f),
              itemBuilder: (_) => [
                PopupMenuItem(value: _renomear, child: const Text('Renomear')),
                PopupMenuItem(value: _excluir, child: const Text('Excluir')),
              ],
            ),
          ),
        ),
      const SizedBox(height: 8),
      const Text(
        'No WhatsApp, segure o arquivo .bin, toque em Compartilhar e '
        'escolha Atualizador RadCom.',
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => _tentar(widget.recebidos.selecionar),
        icon: const Icon(Icons.folder_open),
        label: const Text('Selecionar arquivo'),
      ),
    ];
  }

  List<Widget> _parteEquipamento(BuildContext context) {
    final f = _firmware;
    if (f == null) {
      return const [Text('Escolha um firmware primeiro.')];
    }
    final certas = <RedeWifi>[], outras = <RedeWifi>[];
    for (final r in _redes ?? const <RedeWifi>[]) {
      (f.combina(r.ssid) ? certas : outras).add(r);
    }
    return [
      if (_buscando) const LinearProgressIndicator(),
      if (_erroRedes != null) _erroDeRedes(_erroRedes!),
      for (final r in certas)
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: ListTile(
            title: Text(r.ssid),
            subtitle: Text('Combina com o firmware\nSinal ${_sinal(r.sinal)}'),
            onTap: () => _atualizar(r, f),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Acesso de ${r.ssid}',
                  onPressed: () => _abrirAjustes(raizDaRede(r.ssid)),
                  icon: const Icon(Icons.settings),
                ),
                FilledButton(
                  onPressed: () => _atualizar(r, f),
                  child: const Text('Conectar'),
                ),
              ],
            ),
          ),
        ),
      if (!_buscando && _erroRedes == null && certas.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'Nenhum equipamento deste firmware por perto. Ligue o '
            'Wi-Fi do equipamento, espere alguns segundos e toque em '
            'Buscar.',
          ),
        ),
      if (outras.isNotEmpty)
        ExpansionTile(
          title: Text('Outras redes (${outras.length})'),
          children: [
            for (final r in outras)
              ListTile(
                leading: const Icon(Icons.wifi),
                title: Text(r.ssid),
                subtitle: const Text('Não parece ser deste firmware'),
                onTap: () => _atualizar(r, f),
              ),
          ],
        ),
    ];
  }

  Widget _erroDeRedes(Falha e) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(e.mensagem),
        if (e is LocalizacaoDesligada)
          TextButton(
            onPressed: widget.wifi.abrirLocalizacao,
            child: const Text('Ligar localização'),
          ),
        if (e is WifiDesligado)
          TextButton(
            onPressed: widget.wifi.abrirConfiguracoes,
            child: const Text('Ligar Wi-Fi'),
          ),
      ],
    ),
  );

  static String _sinal(int dbm) =>
      dbm >= -60 ? 'forte' : (dbm >= -75 ? 'médio' : 'fraco');
}
