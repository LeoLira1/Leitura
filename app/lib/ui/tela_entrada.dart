import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dados/conta.dart';
import 'tema.dart';

/// "Quem vai ler?": Leo ou Fran.
class TelaEntrada extends StatelessWidget {
  const TelaEntrada({super.key, required this.conta});
  final Conta conta;

  static const pessoas = [('leo', 'Leo'), ('fran', 'Fran')];

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Icon(Icons.auto_stories_outlined, size: 64, color: Cores.ambar),
                  const SizedBox(height: 20),
                  const Text('Quem vai ler?', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                  if (conta.aviso != null) ...[
                    const SizedBox(height: 12),
                    Text(conta.aviso!, textAlign: TextAlign.center, style: const TextStyle(color: Cores.suave)),
                  ],
                  const SizedBox(height: 32),
                  for (final (id, nome) in pessoas)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Material(
                        color: Cores.cartao,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Cores.borda)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => unawaited(Navigator.push(
                            context,
                            MaterialPageRoute<void>(builder: (_) => _TelaEntrar(conta: conta, pessoa: id, nome: nome)),
                          )),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
                            child: Row(children: [
                              Expanded(child: Text(nome, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600))),
                              const Icon(Icons.chevron_right, color: Cores.suave),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  const Text(versaoApp, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Cores.suave)),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _TelaEntrar extends StatelessWidget {
  const _TelaEntrar({required this.conta, required this.pessoa, required this.nome});
  final Conta conta;
  final String pessoa;
  final String nome;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(nome)),
        body: PedirPin(
          titulo: 'Digite seu PIN',
          aoCompletar: (pin) => conta.entrar(pessoa, pin),
          rodape: TextButton(
            onPressed: () => unawaited(Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => _TelaPrimeiroAcesso(conta: conta, pessoa: pessoa, nome: nome)),
            )),
            child: const Text('Primeiro acesso ou esqueci o PIN'),
          ),
        ),
      );
}

/// Código de convite e, depois, o PIN novo duas vezes.
class _TelaPrimeiroAcesso extends StatefulWidget {
  const _TelaPrimeiroAcesso({required this.conta, required this.pessoa, required this.nome});
  final Conta conta;
  final String pessoa;
  final String nome;
  @override
  State<_TelaPrimeiroAcesso> createState() => _TelaPrimeiroAcessoState();
}

class _TelaPrimeiroAcessoState extends State<_TelaPrimeiroAcesso> {
  final _codigo = TextEditingController();
  bool _criando = false;
  String? _erro;

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  void _continuar() {
    final ok = _codigo.text.replaceAll(RegExp('[^0-9A-Za-z]'), '').length == 8;
    setState(() {
      _erro = ok ? null : 'O código tem 8 letras e números.';
      _criando = ok;
    });
    if (ok) FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Primeiro acesso · ${widget.nome}')),
        body: _criando
            ? PedirPinNovo(
                aoCompletar: (pin) => widget.conta.primeiroAcesso(widget.pessoa, _codigo.text, pin),
                aoFalhar: (e) => setState(() {
                  _erro = e.mensagem;
                  _criando = false;
                }),
              )
            : SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('Digite o código de convite. Ele vale por 24 horas e só pode ser usado uma vez.', style: TextStyle(color: Cores.suave, height: 1.4)),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _codigo,
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.characters,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 24, letterSpacing: 3, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(labelText: 'Código de convite', hintText: 'XXXX-XXXX', errorText: _erro, errorMaxLines: 3),
                      onSubmitted: (_) => _continuar(),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(onPressed: _continuar, child: const Text('Continuar')),
                    const SizedBox(height: 24),
                    Text('Para conseguir um código, peça ao Claude: "gera um convite de leitura para ${widget.nome}".',
                        style: const TextStyle(color: Cores.suave, height: 1.4)),
                  ]),
                ),
              ),
      );
}

class TelaTrocarPin extends StatefulWidget {
  const TelaTrocarPin({super.key, required this.conta});
  final Conta conta;
  @override
  State<TelaTrocarPin> createState() => _TelaTrocarPinState();
}

class _TelaTrocarPinState extends State<TelaTrocarPin> {
  String? _atual;
  String? _erro;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Trocar PIN')),
        body: _atual == null
            ? PedirPin(titulo: 'PIN atual', erro: _erro, aoCompletar: (p) async => setState(() => _atual = p))
            : PedirPinNovo(
                aoCompletar: (novo) async {
                  await widget.conta.trocarPin(_atual!, novo);
                  if (context.mounted) Navigator.pop(context, true);
                },
                aoFalhar: (e) => setState(() {
                  _erro = e.mensagem;
                  _atual = null;
                }),
              ),
      );
}

/// Pede o PIN novo e a confirmação.
class PedirPinNovo extends StatefulWidget {
  const PedirPinNovo({super.key, required this.aoCompletar, required this.aoFalhar});
  final Future<void> Function(String pin) aoCompletar;
  final void Function(ErroApi) aoFalhar;
  @override
  State<PedirPinNovo> createState() => _PedirPinNovoState();
}

class _PedirPinNovoState extends State<PedirPinNovo> {
  String? _pin;
  String? _erro;

  @override
  Widget build(BuildContext context) => PedirPin(
        key: ValueKey(_pin),
        titulo: _pin == null ? 'Crie um PIN de 4 números' : 'Repita o PIN',
        erro: _erro,
        aoCompletar: (p) async {
          if (_pin == null) {
            setState(() {
              _pin = p;
              _erro = null;
            });
          } else if (p != _pin) {
            setState(() {
              _pin = null;
              _erro = 'Os dois PINs não são iguais. Tente de novo.';
            });
          } else {
            try {
              await widget.aoCompletar(p);
            } on ErroApi catch (e) {
              if (mounted) widget.aoFalhar(e);
            }
          }
        },
      );
}

/// Teclado de números. Ao quarto número, chama [aoCompletar]; se ele lançar [ErroApi], mostra e limpa.
class PedirPin extends StatefulWidget {
  const PedirPin({super.key, required this.titulo, required this.aoCompletar, this.erro, this.rodape});
  final String titulo;
  final Future<void> Function(String pin) aoCompletar;
  final String? erro;
  final Widget? rodape;
  @override
  State<PedirPin> createState() => _PedirPinState();
}

class _PedirPinState extends State<PedirPin> {
  String _pin = '';
  late String? _erro = widget.erro;
  bool _enviando = false;

  Future<void> _tecla(String n) async {
    if (_enviando || _pin.length == 4) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _pin += n;
      _erro = null;
      _enviando = _pin.length == 4;
    });
    if (!_enviando) return;
    String? erro;
    try {
      await widget.aoCompletar(_pin);
    } on ErroApi catch (e) {
      erro = e.mensagem;
    } catch (_) {
      erro = 'Algo deu errado neste aparelho. Confira se há espaço livre e tente de novo.';
    }
    if (!mounted) return;
    setState(() {
      _pin = '';
      _erro = erro;
      _enviando = false;
    });
  }

  Widget _botao(String n) => SizedBox.square(
        dimension: 76,
        child: TextButton(
          style: TextButton.styleFrom(shape: const CircleBorder(), backgroundColor: Cores.cartao, foregroundColor: Cores.texto),
          onPressed: () => unawaited(_tecla(n)),
          child: Text(n, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w500)),
        ),
      );

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(widget.titulo, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              const SizedBox(height: 24),
              Semantics(
                label: '${_pin.length} de 4 números digitados',
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < 4; i++)
                    Container(
                      width: 16,
                      height: 16,
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < _pin.length ? Cores.ambar : null,
                        border: Border.all(color: i < _pin.length ? Cores.ambar : Cores.suave, width: 2),
                      ),
                    ),
                ]),
              ),
              SizedBox(
                height: 72,
                child: Center(
                  child: _enviando
                      ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))
                      : _erro == null
                          ? null
                          : Text(_erro!, textAlign: TextAlign.center, style: const TextStyle(color: Cores.rosa)),
                ),
              ),
              for (final l in const ['123', '456', '789'])
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(mainAxisSize: MainAxisSize.min, spacing: 20, children: [for (final n in l.split('')) _botao(n)]),
                ),
              Row(mainAxisSize: MainAxisSize.min, spacing: 20, children: [
                const SizedBox.square(dimension: 76),
                _botao('0'),
                SizedBox.square(
                  dimension: 76,
                  child: IconButton(
                    tooltip: 'Apagar',
                    icon: const Icon(Icons.backspace_outlined),
                    onPressed: _pin.isEmpty || _enviando ? null : () => setState(() => _pin = _pin.substring(0, _pin.length - 1)),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              ?widget.rodape,
            ]),
          ),
        ),
      );
}
