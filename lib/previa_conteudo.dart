import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:testeapp/quill_midia.dart';
import 'package:testeapp/tema.dart';

/// Prévia do microconteúdo durante a edição (etapa 47, doc 18).
///
/// Mostra o que está no formulário de `criar_conteudo.dart` do jeito que o
/// aluno verá na leitura (`resumo.dart`), SEM salvar e sem ler nem gravar nada
/// no banco: os dados chegam prontos em [DadosDaPrevia].
///
/// - Celular: [PreviaConteudo], tela cheia aberta pelo ícone do olho.
/// - Tela larga (web, computador): [CelularDaPrevia], a mesma prévia dentro do
///   desenho de um celular, ao lado do formulário, atualizada enquanto o
///   professor digita.
///
/// [inferência] O layout repete partes de `resumo.dart` (cabeçalho, cartões,
/// leitor Quill, referências) para não mexer nele agora; dá para unificar na
/// limpeza do marco 05.

/// Tudo o que a prévia mostra, tirado do formulário no momento.
class DadosDaPrevia {
  const DadosDaPrevia({
    required this.tituloTopico,
    required this.titulo,
    required this.codigo,
    required this.versao,
    required this.tempo,
    required this.objetivo,
    required this.conteudo,
    required this.exemplo,
    required this.referencias,
    required this.questoes,
    required this.publicoAlvo,
    required this.preRequisitos,
    required this.nivelBloom,
    required this.dificuldade,
  });

  /// Título do tópico (vai na barra do topo, como na leitura).
  final String? tituloTopico;
  final String titulo;

  /// Código da versão publicada (correção). Nulo = gerado na publicação.
  final String? codigo;
  final int versao;
  final int? tempo;
  final String objetivo;

  /// Delta do Quill (`document.toDelta().toJson()`); nulo = sem texto.
  final List<dynamic>? conteudo;
  final List<dynamic>? exemplo;
  final List<String> referencias;

  /// Questões do formulário: `enunciado`, `alternativas` [{texto, feedback}]
  /// e `correta` (índice; pode faltar).
  final List<Map<String, dynamic>> questoes;

  // Dados que o aluno não vê, mas o revisor avalia.
  final String publicoAlvo;
  final List<String> preRequisitos;
  final String? nivelBloom;
  final String? dificuldade;
}

/// Celular: prévia em tela cheia.
class PreviaConteudo extends StatelessWidget {
  const PreviaConteudo({super.key, required this.dados});

  final DadosDaPrevia dados;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Prévia'), elevation: 0),
      body: CorpoDaPrevia(dados: dados),
    );
  }
}

/// Tela larga: a prévia dentro do desenho de um celular.
class CelularDaPrevia extends StatelessWidget {
  const CelularDaPrevia({super.key, required this.dados});

  final DadosDaPrevia dados;

  /// Tamanho da tela do "celular" (proporção de um aparelho comum).
  static const double largura = 340;
  static const double alturaMaxima = 720;
  static const double _borda = 10;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, limites) {
      final altura = limites.maxHeight.isFinite
          ? limites.maxHeight.clamp(360.0, alturaMaxima)
          : alturaMaxima;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: largura + 2 * _borda,
            height: altura - 28,
            padding: const EdgeInsets.all(_borda),
            decoration: BoxDecoration(
              color: const Color(0xFF1F1B24),
              borderRadius: BorderRadius.circular(40),
              boxShadow: [
                BoxShadow(
                  color: cores.shadow.withValues(alpha: 0.18),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              // A tela do "celular" é uma tela à parte: sem a área segura do
              // aparelho de verdade e com a largura do desenho.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                removeLeft: true,
                removeRight: true,
                child: Scaffold(
                  appBar: AppBar(
                    automaticallyImplyLeading: false,
                    // Só desenho: a seta de voltar que o aluno verá.
                    leading: const Icon(Icons.arrow_back),
                    title: Text(dados.tituloTopico ?? 'Tópico',
                        overflow: TextOverflow.ellipsis),
                    elevation: 0,
                  ),
                  body: CorpoDaPrevia(dados: dados),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Prévia: vista do aluno',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: cores.onSurfaceVariant),
          ),
        ],
      );
    });
  }
}

/// Conteúdo da prévia, comum ao celular e à tela larga.
///
/// Os textos Quill ganham controladores PRÓPRIOS, só de leitura, feitos a
/// partir de uma cópia do Delta: os do formulário não são tocados. Na tela
/// larga, a prévia é redesenhada a cada tecla; o documento só é refeito
/// quando o Delta muda de verdade.
class CorpoDaPrevia extends StatefulWidget {
  const CorpoDaPrevia({super.key, required this.dados});

  final DadosDaPrevia dados;

  @override
  State<CorpoDaPrevia> createState() => _CorpoDaPreviaState();
}

class _CorpoDaPreviaState extends State<CorpoDaPrevia> {
  final _conteudo = _Leitor();
  final _exemplo = _Leitor();

  @override
  void initState() {
    super.initState();
    _conteudo.atualizar(widget.dados.conteudo);
    _exemplo.atualizar(widget.dados.exemplo);
  }

  @override
  void didUpdateWidget(CorpoDaPrevia antigo) {
    super.didUpdateWidget(antigo);
    _conteudo.atualizar(widget.dados.conteudo);
    _exemplo.atualizar(widget.dados.exemplo);
  }

  @override
  void dispose() {
    _conteudo.dispose();
    _exemplo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dados = widget.dados;
    final conteudo = _conteudo.controlador;
    final exemplo = _exemplo.controlador;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _faixa(context),
        const SizedBox(height: 16),
        _cabecalho(context, dados),
        const SizedBox(height: 16),
        _secao(
          context,
          null,
          conteudo == null
              ? const Text('Este conteúdo ainda não tem texto.')
              : _leitorQuill(context, conteudo),
        ),
        if (exemplo != null) ...[
          const SizedBox(height: 16),
          _secao(context, 'Exemplo resolvido', _leitorQuill(context, exemplo)),
        ],
        ..._referencias(context, dados.referencias),
        const SizedBox(height: 16),
        _questoes(context, dados.questoes),
        const SizedBox(height: 16),
        _dadosDaRevisao(context, dados),
      ],
    );
  }

  /// Aviso de que é prévia e de que nada foi salvo por ela.
  Widget _faixa(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cores.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.visibility_outlined, color: cores.onSecondaryContainer, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Prévia: é assim que o aluno verá depois da publicação. Mostra o '
              'que está no formulário agora, mesmo o que ainda não foi salvo.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cores.onSecondaryContainer),
            ),
          ),
        ],
      ),
    );
  }

  /// Título, código, versão, tempo e objetivo (como em `resumo.dart`).
  Widget _cabecalho(BuildContext context, DadosDaPrevia dados) {
    final tema = Theme.of(context);
    final detalhe = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.onSurfaceVariant,
    );
    final titulo = dados.titulo.trim();
    final objetivo = dados.objetivo.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo.isEmpty ? '(sem título)' : titulo,
          style: tema.textTheme.headlineSmall,
        ),
        const SizedBox(height: 4),
        Text(
          [
            // O código só nasce na publicação (CLAUDE.md 5.2); a correção
            // mantém o da versão publicada (5.7).
            dados.codigo ?? 'código gerado na publicação',
            if (dados.versao > 1) 'versão ${dados.versao}',
            if (dados.tempo != null) '${dados.tempo} min',
          ].join(' · '),
          style: detalhe,
        ),
        const SizedBox(height: 12),
        Text('Objetivo', style: tema.textTheme.titleSmall),
        const SizedBox(height: 2),
        objetivo.isEmpty ? Text('Sem objetivo.', style: detalhe) : Text(objetivo),
      ],
    );
  }

  Widget _secao(BuildContext context, String? titulo, Widget filho) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTema.cartao(context, sombra: false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo != null) ...[
            Text(titulo, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
          ],
          filho,
        ],
      ),
    );
  }

  /// Quill só de leitura, com as mesmas imagens e links da leitura.
  Widget _leitorQuill(BuildContext context, QuillController controller) {
    return QuillEditor.basic(
      controller: controller,
      config: QuillEditorConfig(
        scrollable: false,
        showCursor: false,
        expands: false,
        embedBuilders: embedsDeImagem(),
        onLaunchUrl: (link) => abrirLinkComConfirmacao(context, link),
      ),
    );
  }

  List<Widget> _referencias(BuildContext context, List<String> lista) {
    final tema = Theme.of(context);
    return [
      const SizedBox(height: 16),
      Text('Referências', style: tema.textTheme.titleSmall),
      const SizedBox(height: 4),
      if (lista.isEmpty)
        Text('Sem referências.',
            style: tema.textTheme.bodySmall
                ?.copyWith(color: tema.colorScheme.onSurfaceVariant)),
      for (final r in lista)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text('• $r', style: tema.textTheme.bodySmall),
        ),
    ];
  }

  /// Questões em lista fixa (Q1 = a): enunciado, alternativas com a correta
  /// marcada e o feedback de cada uma. O aluno as vê uma por vez, depois do
  /// conteúdo; aqui ficam todas juntas para conferir.
  Widget _questoes(BuildContext context, List<Map<String, dynamic>> questoes) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final detalhe = tema.textTheme.bodySmall?.copyWith(color: cores.onSurfaceVariant);
    return _secao(
      context,
      'Questões · ${questoes.length}',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('O aluno responde uma por vez, depois de ler. A correta e o '
              'feedback só aparecem para ele depois de responder.', style: detalhe),
          if (questoes.isEmpty) ...[
            const SizedBox(height: 8),
            Text('Nenhuma questão ainda.', style: detalhe),
          ],
          for (var i = 0; i < questoes.length; i++) ...[
            const SizedBox(height: 12),
            if (i > 0) const Divider(height: 1),
            if (i > 0) const SizedBox(height: 12),
            Text('${i + 1}. ${(questoes[i]['enunciado'] ?? '').toString()}',
                style: tema.textTheme.titleSmall),
            if (questoes[i]['correta'] == null) ...[
              const SizedBox(height: 4),
              Text('Sem alternativa correta marcada.',
                  style: tema.textTheme.bodySmall?.copyWith(color: cores.error)),
            ],
            ..._alternativas(context, questoes[i]),
          ],
        ],
      ),
    );
  }

  List<Widget> _alternativas(BuildContext context, Map<String, dynamic> questao) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final alternativas = questao['alternativas'] as List? ?? const [];
    final correta = questao['correta'];
    return [
      for (var j = 0; j < alternativas.length; j++)
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: j == correta ? AppTema.acertoSuave : cores.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${String.fromCharCode(65 + j)})',
                  style: tema.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((alternativas[j]['texto'] ?? '').toString()),
                    if ((alternativas[j]['feedback'] ?? '').toString().trim().isNotEmpty)
                      Text(
                        'Feedback: ${alternativas[j]['feedback']}',
                        style: tema.textTheme.bodySmall
                            ?.copyWith(color: cores.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              if (j == correta)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.check_circle, color: AppTema.acerto, size: 20),
                ),
            ],
          ),
        ),
    ];
  }

  /// Q2 = b: o que o aluno não vê, mas o revisor avalia, num cartão recolhido.
  Widget _dadosDaRevisao(BuildContext context, DadosDaPrevia dados) {
    final tema = Theme.of(context);
    String ou(String? texto) =>
        (texto == null || texto.trim().isEmpty) ? '—' : texto.trim();
    Widget linha(String rotulo, String valor) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$rotulo: ', style: const TextStyle(fontWeight: FontWeight.bold)),
            TextSpan(text: valor),
          ])),
        );
    return Container(
      decoration: AppTema.cartao(context, sombra: false),
      child: Theme(
        // Sem as linhas que o ExpansionTile desenha ao abrir.
        data: tema.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text('Dados para a revisão', style: tema.textTheme.titleSmall),
          subtitle: Text('O aluno não vê estes dados.', style: tema.textTheme.bodySmall),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            linha('Público-alvo', ou(dados.publicoAlvo)),
            linha('Pré-requisitos',
                dados.preRequisitos.isEmpty ? '—' : dados.preRequisitos.join('; ')),
            linha('Nível de Bloom', ou(dados.nivelBloom)),
            linha('Dificuldade', ou(dados.dificuldade)),
          ],
        ),
      ),
    );
  }
}

/// Controlador Quill só de leitura que só refaz o documento quando o Delta
/// muda (a comparação é pelo texto JSON).
class _Leitor {
  QuillController? controlador;
  String? _json;

  void atualizar(List<dynamic>? delta) {
    final json = delta == null ? null : jsonEncode(delta);
    if (json == _json) return;
    _json = json;
    Document? documento;
    if (delta != null && delta.isNotEmpty) {
      try {
        documento = Document.fromJson(delta);
        if (documento.isEmpty()) documento = null;
      } catch (_) {
        documento = null; // Delta inválido: trata como "sem texto"
      }
    }
    if (documento == null) {
      // O editor de leitura ainda usa o controlador até o próximo desenho:
      // só é liberado depois dele.
      final antigo = controlador;
      controlador = null;
      if (antigo != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => antigo.dispose());
      }
    } else if (controlador == null) {
      controlador = QuillController(
        document: documento,
        selection: const TextSelection.collapsed(offset: 0),
        readOnly: true,
      );
    } else {
      controlador!.document = documento;
    }
  }

  void dispose() => controlador?.dispose();
}
