import 'package:material_ui/material_ui.dart';

import '../core/ajustes.dart';

class TelaAjustes extends StatefulWidget {
  const TelaAjustes({
    super.key,
    required this.raiz,
    required this.atuais,
    required this.cofre,
  });

  /// Começo do nome da rede, comum aos equipamentos do mesmo tipo.
  final String raiz;
  final Ajustes atuais;
  final CofreAjustes cofre;

  @override
  State<TelaAjustes> createState() => _TelaAjustesState();
}

class _TelaAjustesState extends State<TelaAjustes> {
  final _form = GlobalKey<FormState>();
  late final _wifi = TextEditingController(text: widget.atuais.senhaWifi);
  late final _usuario = TextEditingController(text: widget.atuais.usuario);
  late final _senha = TextEditingController(text: widget.atuais.senha);
  bool _mostrar = false;

  @override
  void dispose() {
    for (final c in [_wifi, _usuario, _senha]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _salvar() async {
    if (!_form.currentState!.validate()) return;
    final a = Ajustes(
      senhaWifi: _wifi.text,
      usuario: _usuario.text.trim(),
      senha: _senha.text,
    );
    try {
      await widget.cofre.salvar(widget.raiz, a);
      if (mounted) Navigator.of(context).pop(a);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não foi possível salvar os ajustes.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    String? obrigatorio(String? v) =>
        v == null || v.trim().isEmpty ? 'Preencha este campo' : null;
    Widget campo(TextEditingController c, String nome,
            {bool segredo = false,
            String? ajuda,
            String? Function(String?)? validar}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TextFormField(
            controller: c,
            obscureText: segredo && !_mostrar,
            autocorrect: false,
            enableSuggestions: false,
            validator: validar,
            decoration: InputDecoration(
                labelText: nome,
                helperText: ajuda,
                helperMaxLines: 3,
                border: const OutlineInputBorder()),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Acesso ao equipamento')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Vale para todas as redes ${widget.raiz}… Só é preciso '
                      'preencher uma vez.'),
                  const SizedBox(height: 16),
                  campo(_wifi, 'Senha do Wi-Fi da ESP',
                      segredo: true,
                      validar: (v) => v!.isNotEmpty && v.length < 8
                          ? 'A senha tem pelo menos 8 caracteres'
                          : null),
                  campo(_usuario, 'Usuário de atualização',
                      validar: obrigatorio),
                  campo(_senha, 'Senha de atualização',
                      segredo: true, validar: obrigatorio),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mostrar senhas'),
                    value: _mostrar,
                    onChanged: (v) => setState(() => _mostrar = v),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _salvar, child: const Text('Salvar')),
                ]),
          ),
        ),
      ),
    );
  }
}
