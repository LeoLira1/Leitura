/// Só o necessário do CSS dos EPUBs: negrito, itálico, alinhamento, tamanho e texto escondido.
/// Muitos livros marcam isso por classe (ex.: Calibre), não por tag.
library;

class EstiloCss {
  const EstiloCss({this.negrito, this.italico, this.alinhamento, this.escala, this.oculto});
  final bool? negrito;
  final bool? italico;
  final String? alinhamento;
  final double? escala;
  final bool? oculto;

  EstiloCss sobre(EstiloCss o) => EstiloCss(
        negrito: negrito ?? o.negrito,
        italico: italico ?? o.italico,
        alinhamento: alinhamento ?? o.alinhamento,
        escala: escala ?? o.escala,
        oculto: oculto ?? o.oculto,
      );
}

EstiloCss lerDeclaracoes(String css) {
  bool? negrito, italico, oculto;
  String? alinhamento;
  double? escala;
  for (final d in css.split(';')) {
    final i = d.indexOf(':');
    if (i < 0) continue;
    final nome = d.substring(0, i).trim().toLowerCase();
    final v = d.substring(i + 1).replaceAll('!important', '').trim().toLowerCase();
    switch (nome) {
      case 'font-weight':
        final n = int.tryParse(v);
        negrito = n != null ? n >= 600 : v.startsWith('bold');
      case 'font-style':
        italico = v == 'italic' || v == 'oblique';
      case 'text-align':
        alinhamento = v;
      case 'display':
        oculto = v == 'none';
      case 'font-size':
        final m = RegExp(r'^([\d.]+)(em|rem|%)$').firstMatch(v);
        final n = m == null ? null : double.tryParse(m[1]!);
        if (n != null) escala = m![2] == '%' ? n / 100 : n;
    }
  }
  return EstiloCss(negrito: negrito, italico: italico, alinhamento: alinhamento, escala: escala, oculto: oculto);
}

class FolhaCss {
  final Map<String, EstiloCss> _regras = {};

  void adicionar(String css) {
    final limpo = css.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '').replaceAll(RegExp(r'@(import|charset|namespace)[^;]*;'), '');
    for (final m in RegExp(r'([^{}]+)\{([^{}]*)\}').allMatches(limpo)) {
      EstiloCss? e;
      for (final s in m[1]!.split(',')) {
        final sel = s.trim();
        // Só seletores simples: "p", ".classe" e "p.classe".
        if (!RegExp(r'^[A-Za-z][\w-]*$|^[A-Za-z]?[\w-]*\.[\w-]+$').hasMatch(sel)) continue;
        e ??= lerDeclaracoes(m[2]!);
        final i = sel.indexOf('.');
        final chave = i < 0 ? sel.toLowerCase() : sel.substring(0, i).toLowerCase() + sel.substring(i);
        final antes = _regras[chave];
        _regras[chave] = antes == null ? e : e.sobre(antes);
      }
    }
  }

  EstiloCss estilo(String tag, Iterable<String> classes, String? inline) {
    var e = _regras[tag] ?? const EstiloCss();
    for (final prefixo in ['', tag]) {
      for (final c in classes) {
        final r = _regras['$prefixo.$c'];
        if (r != null) e = r.sobre(e);
      }
    }
    return inline == null ? e : lerDeclaracoes(inline).sobre(e);
  }
}
