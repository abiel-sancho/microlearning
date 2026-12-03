import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:testeapp/questoes_aluno.dart';
import 'package:testeapp/quill_midia.dart';

/// Leitura de um microconteúdo (tabela `microconteudos`).
///
/// Mostra o conteúdo do jeito que o aluno verá: título, código, tempo,
/// objetivo, conteúdo central (Quill só leitura), exemplo resolvido (só se
/// houver) e referências. Quem pode abrir é decidido pelo RLS do banco
/// (policy `microconteudos_leitura`): publicado para todos; rascunho só para o
/// autor; em revisão para os professores da disciplina; admin vê tudo.
///
/// Migration 12 (M4.3):
/// - Correção ainda não publicada (`substitui_id`): selo "Correção da versão N"
///   e "Ver a versão publicada" (serve ao autor e ao revisor).
/// - Só para o admin: autor no cabeçalho e menu com Arquivar
///   (`arquivar_microconteudo`) e Transferir autoria (`transferir_autoria`).
///   O banco também recusa essas funções para quem não é admin.
class Resumo extends StatefulWidget {
  const Resumo({super.key, required this.idMicroconteudo});

  final String idMicroconteudo;

  @override
  State<Resumo> createState() => _ResumoState();
}

class _ResumoState extends State<Resumo> {
  final _supabase = Supabase.instance.client;

  bool _carregando = true;
  String? _erro;

  /// Linha do microconteúdo; nula quando não existe ou o RLS não libera.
  Map<String, dynamic>? _micro;

  QuillController? _conteudoController;
  QuillController? _exemploController;

  /// Quem está vendo é admin (`perfis.papel`)? Liga o menu de ações.
  bool _admin = false;

  /// Na correção: código da versão publicada que ela substitui.
  String? _codigoOriginal;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _conteudoController?.dispose();
    _exemploController?.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final id = int.tryParse(widget.idMicroconteudo);
    if (id == null) {
      setState(() {
        _carregando = false;
        _micro = null;
      });
      return;
    }

    try {
      final linha = await _supabase
          .from('microconteudos')
          .select('id, titulo, codigo, status, objetivo, tempo_estimado_min, '
              'conteudo_central, exemplo, referencias, versao, substitui_id, autor_id, '
              'perfis(nome), '
              // Só o id das questões, para contar: com a migration 10 o app lê
              // `questoes` coluna a coluna, e o `questoes(count)` do PostgREST
              // pede a tabela inteira (erro 42501, permission denied).
              'topicos(codigo, titulo, unidades(disciplina_id)), questoes(id)')
          .eq('id', id)
          .maybeSingle();

      // Correção: código da original (publicada, então qualquer um a lê).
      String? codigoOriginal;
      final substitui = linha?['substitui_id'];
      if (substitui != null) {
        final original = await _supabase
            .from('microconteudos')
            .select('codigo')
            .eq('id', substitui)
            .maybeSingle();
        codigoOriginal = original?['codigo'] as String?;
      }

      final admin = await _ehAdmin();
      if (!mounted) return;

      // Troca os controladores antigos (caso de "puxar para atualizar").
      _conteudoController?.dispose();
      _exemploController?.dispose();
      _conteudoController = _controladorLeitura(linha?['conteudo_central']);
      _exemploController = _controladorLeitura(linha?['exemplo']);

      setState(() {
        _micro = linha;
        _codigoOriginal = codigoOriginal;
        _admin = admin;
        _erro = null;
        _carregando = false;
      });
    } catch (erro, pilha) {
      debugPrint('Erro ao carregar o microconteúdo: $erro\n$pilha');
      if (!mounted) return;
      setState(() {
        _erro = 'Não foi possível carregar o conteúdo. Verifique a conexão.';
        _carregando = false;
      });
    }
  }

  /// Mesmo padrão de `topicos.dart`: papel em `perfis`. Na dúvida, false.
  Future<bool> _ehAdmin() async {
    final usuario = _supabase.auth.currentUser;
    if (usuario == null) return false;
    try {
      final perfil = await _supabase
          .from('perfis')
          .select('papel')
          .eq('id', usuario.id)
          .maybeSingle();
      return perfil?['papel'] == 'admin';
    } catch (erro, pilha) {
      debugPrint('Erro ao carregar o papel: $erro\n$pilha');
      return false;
    }
  }

  /// Monta um controlador Quill só de leitura a partir do Delta salvo pelo
  /// formulário (`document.toDelta().toJson()`). Nulo quando não há texto.
  QuillController? _controladorLeitura(dynamic delta) {
    if (delta is! List || delta.isEmpty) return null;
    try {
      final documento = Document.fromJson(delta);
      if (documento.isEmpty()) return null;
      return QuillController(
        document: documento,
        selection: const TextSelection.collapsed(offset: 0),
        readOnly: true,
      );
    } catch (_) {
      // Delta inválido: trata como "sem texto" em vez de travar a tela.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final topico = _micro?['topicos'] as Map<String, dynamic>?;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text((topico?['titulo'] ?? '').toString()),
        actions: [
          // Reportar erro (CLAUDE.md 5.9): só em conteúdo publicado
          // (decisão de 27/11; em revisão, o colega já avalia pela rubrica).
          if (_micro?['status'] == 'publicado')
            IconButton(
              tooltip: 'Reportar erro',
              onPressed: _reportarErro,
              icon: const Icon(Icons.flag_outlined),
            ),
          IconButton(
            tooltip: 'Ir para Disciplinas',
            onPressed: () => irParaDisciplinas(context),
            icon: const Icon(Icons.menu_book),
          ),
          if (_admin && _micro != null && _micro!['status'] != 'arquivado')
            PopupMenuButton<String>(
              tooltip: 'Ações do admin',
              onSelected: (acao) => acao == 'arquivar' ? _arquivar() : _transferir(),
              itemBuilder: (_) => [
                if (_micro!['status'] == 'publicado')
                  const PopupMenuItem(
                    value: 'arquivar',
                    child: ListTile(
                      leading: Icon(Icons.archive_outlined),
                      title: Text('Arquivar'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                const PopupMenuItem(
                  value: 'transferir',
                  child: ListTile(
                    leading: Icon(Icons.swap_horiz),
                    title: Text('Transferir autoria'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
        ],
      ),
      body: _corpo(context),
    );
  }

  /// Diálogo "O que está errado?" → grava em `reportes_erro`. `usuario_id`
  /// e `status = aberto` vêm do banco (default e policy `reportes_erro_criar`).
  Future<void> _reportarErro() async {
    final id = _micro?['id'];
    if (id == null) return;
    // O diálogo é um widget próprio: ele cria o controlador do texto e só o
    // apaga quando sai de vez da tela (depois da animação de fechar). Apagar
    // aqui, logo depois do showDialog, dava a tela vermelha
    // "'_dependents.isEmpty': is not true" (etapa 30).
    final descricao = await showDialog<String>(
      context: context,
      // Um toque fora não fecha: o texto digitado se perderia.
      barrierDismissible: false,
      builder: (contexto) => const _DialogoReporte(),
    );
    if (descricao == null || descricao.isEmpty || !mounted) return;

    final mensageiro = ScaffoldMessenger.of(context);
    try {
      await _supabase.from('reportes_erro').insert({
        'microconteudo_id': id,
        'descricao': descricao,
      });
      mensageiro.showSnackBar(const SnackBar(
        content: Text('Obrigado! O autor e a coordenação vão ver o seu reporte.'),
      ));
    } catch (erro, pilha) {
      debugPrint('Erro ao reportar: $erro\n$pilha');
      mensageiro.showSnackBar(const SnackBar(
        content: Text('Não foi possível enviar o reporte. Verifique a conexão.'),
      ));
    }
  }

  // ---------------------------------------------------------------------------
  // Ações do admin (funções da migration 12)
  // ---------------------------------------------------------------------------

  Future<void> _arquivar() async {
    final micro = _micro;
    if (micro == null) return;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Arquivar conteúdo?'),
        content: Text('"${micro['titulo']}" deixa de aparecer para os alunos, e as '
            'questões dele na revisão dos alunos ficam suspensas. O app não desfaz isso.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contexto, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(contexto, true),
            child: Text('Arquivar',
                style: TextStyle(color: Theme.of(contexto).colorScheme.error)),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    try {
      await _supabase.rpc('arquivar_microconteudo', params: {'p_microconteudo': micro['id']});
      _mensagem('Conteúdo arquivado.');
      await _carregar();
    } catch (erro, pilha) {
      debugPrint('Erro ao arquivar: $erro\n$pilha');
      _mensagem(_traduzirErro(erro, 'Não foi possível arquivar.'));
    }
  }

  Future<void> _transferir() async {
    final micro = _micro;
    final disciplina = (micro?['topicos'] as Map?)?['unidades']?['disciplina_id'];
    if (micro == null || disciplina == null) return;

    List<Map<String, dynamic>> professores;
    try {
      // O admin lê todos os vínculos e perfis (policies da migration 2).
      final linhas = await _supabase
          .from('professor_disciplinas')
          .select('professor_id, perfis(nome, papel, ativo)')
          .eq('disciplina_id', disciplina);
      professores = [
        for (final l in linhas)
          if (l['professor_id'] != micro['autor_id'] &&
              l['perfis']?['papel'] == 'professor' &&
              l['perfis']?['ativo'] == true)
            {'id': l['professor_id'], 'nome': l['perfis']['nome']},
      ]..sort((a, b) => (a['nome'] as String).compareTo(b['nome'] as String));
    } catch (erro, pilha) {
      debugPrint('Erro ao carregar os professores: $erro\n$pilha');
      _mensagem('Não foi possível carregar os professores. Verifique a conexão.');
      return;
    }
    if (!mounted) return;

    final escolhido = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Transferir autoria para'),
        content: professores.isEmpty
            ? const Text('Não há outro professor ativo vinculado a esta disciplina.')
            : SizedBox(
                width: double.maxFinite,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in professores)
                      ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: Text(p['nome'] as String),
                        onTap: () => Navigator.pop(contexto, p),
                      ),
                  ],
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contexto),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
    if (escolhido == null || !mounted) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Confirmar transferência?'),
        content: Text('"${micro['titulo']}" passa a ser de ${escolhido['nome']}. '
            'Se houver uma correção aberta, ela vai junto.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contexto, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(contexto, true),
            child: const Text('Transferir'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    try {
      await _supabase.rpc('transferir_autoria', params: {
        'p_microconteudo': micro['id'],
        'p_novo_autor': escolhido['id'],
      });
      _mensagem('Autoria transferida para ${escolhido['nome']}.');
      await _carregar();
    } catch (erro, pilha) {
      debugPrint('Erro ao transferir autoria: $erro\n$pilha');
      _mensagem(_traduzirErro(erro, 'Não foi possível transferir a autoria.'));
    }
  }

  /// As funções do banco já falam português (raise exception).
  String _traduzirErro(Object erro, String padrao) {
    if (erro is PostgrestException && erro.code == 'P0001') return erro.message;
    return '$padrao Verifique a conexão e tente de novo.';
  }

  void _mensagem(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  Widget _corpo(BuildContext context) {
    if (_carregando) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_erro != null) {
      return _aviso(context, Icons.wifi_off, _erro!, comBotao: true);
    }
    final micro = _micro;
    if (micro == null) {
      return _aviso(context, Icons.block, 'Conteúdo indisponível.');
    }

    final questoes = micro['questoes'];
    final totalQuestoes = questoes is List ? questoes.length : 0;

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _carregar,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                _cabecalho(context, micro),
                const Divider(height: 32),
                _secao(
                  context,
                  null,
                  _conteudoController == null
                      ? const Text('Este conteúdo ainda não tem texto.')
                      : _leitorQuill(_conteudoController!),
                ),
                if (_exemploController != null) ...[
                  const SizedBox(height: 16),
                  _secao(context, 'Exemplo resolvido', _leitorQuill(_exemploController!)),
                ],
                ..._referencias(context, micro),
              ],
            ),
          ),
        ),
        // Separa a leitura do botão das questões.
        const Divider(height: 1),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              // Não publicado (autor ou revisor conferindo): abre em prévia,
              // sem gravar respostas.
              child: FilledButton.icon(
                onPressed: totalQuestoes == 0
                    ? null
                    : () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => QuestoesAluno(
                              idMicroconteudo: micro['id'] as int,
                              previa: micro['status'] != 'publicado',
                            ),
                          ),
                        ),
                icon: const Icon(Icons.quiz),
                label: Text(totalQuestoes == 0
                    ? 'Sem questões'
                    : 'Questões · $totalQuestoes'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Título, código, tempo, selo de status (se não publicado) e objetivo.
  Widget _cabecalho(BuildContext context, Map<String, dynamic> micro) {
    final tema = Theme.of(context);
    final detalhe = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.onSurfaceVariant,
    );
    final tempo = micro['tempo_estimado_min'];
    final objetivo = (micro['objetivo'] as String?)?.trim() ?? '';
    final selo = _rotuloStatus(micro['status'] as String?);
    final versao = (micro['versao'] as int?) ?? 1;
    final substitui = micro['substitui_id'] as int?;
    // Correção ainda não publicada: aponta para a versão no ar.
    final correcao = substitui != null &&
        micro['status'] != 'publicado' &&
        micro['status'] != 'arquivado';
    final autor = (micro['perfis'] as Map?)?['nome'] as String?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(micro['titulo'] as String? ?? '', style: tema.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text(
          [
            (micro['codigo'] as String?) ?? 'sem código',
            if (versao > 1 && !correcao) 'versão $versao',
            if (tempo != null) '$tempo min',
          ].join(' · '),
          style: detalhe,
        ),
        if (_admin && autor != null) ...[
          const SizedBox(height: 2),
          Text('Autor: $autor', style: detalhe),
        ],
        if (correcao) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(
                avatar: const Icon(Icons.edit_note, size: 18),
                label: Text('Correção da versão ${versao - 1}'
                    '${_codigoOriginal == null ? '' : ' ($_codigoOriginal)'}'),
                visualDensity: VisualDensity.compact,
              ),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Resumo(idMicroconteudo: substitui.toString()),
                  ),
                ),
                child: const Text('Ver a versão publicada'),
              ),
            ],
          ),
        ],
        if (selo != null) ...[
          const SizedBox(height: 8),
          Chip(
            avatar: const Icon(Icons.visibility_outlined, size: 18),
            label: Text(selo),
            visualDensity: VisualDensity.compact,
          ),
        ],
        if (objetivo.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Objetivo', style: tema.textTheme.titleSmall),
          const SizedBox(height: 2),
          Text(objetivo),
        ],
      ],
    );
  }

  /// Avisa quem está vendo algo que o aluno ainda não vê.
  String? _rotuloStatus(String? status) => switch (status) {
        'rascunho' => 'Rascunho: só você vê',
        'em_revisao' => 'Em revisão: ainda não publicado',
        'arquivado' => 'Arquivado',
        _ => null,
      };

  /// Parte do conteúdo com título opcional. Sem caixa nem borda, para a
  /// leitura ser contínua (etapa 57).
  Widget _secao(BuildContext context, String? titulo, Widget filho) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (titulo != null) ...[
          Text(titulo, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
        ],
        filho,
      ],
    );
  }

  /// Editor Quill só de leitura: sem barra, sem cursor, sem rolagem própria.
  Widget _leitorQuill(QuillController controller) {
    return QuillEditor.basic(
      controller: controller,
      config: QuillEditorConfig(
        scrollable: false, // a lista da tela já rola
        showCursor: false,
        expands: false,
        // Imagens e links (M2.5): os mesmos desenhos do editor; o link pede
        // confirmação antes de sair do app.
        embedBuilders: embedsDeImagem(),
        onLaunchUrl: (link) => abrirLinkComConfirmacao(context, link),
      ),
    );
  }

  List<Widget> _referencias(BuildContext context, Map<String, dynamic> micro) {
    final lista = (micro['referencias'] as List?)
            ?.map((r) => r.toString().trim())
            .where((r) => r.isNotEmpty)
            .toList() ??
        const <String>[];
    if (lista.isEmpty) return const [];

    final tema = Theme.of(context);
    return [
      const Divider(height: 32),
      Text('Referências', style: tema.textTheme.titleSmall),
      const SizedBox(height: 4),
      for (final r in lista)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text('• $r', style: tema.textTheme.bodySmall),
        ),
    ];
  }

  Widget _aviso(BuildContext context, IconData icone, String texto, {bool comBotao = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(texto, textAlign: TextAlign.center),
            if (comBotao) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () {
                  setState(() => _carregando = true);
                  _carregar();
                },
                child: const Text('Tentar de novo'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Diálogo "Reportar erro": devolve o texto digitado (ou nulo, se cancelar).
class _DialogoReporte extends StatefulWidget {
  const _DialogoReporte();

  @override
  State<_DialogoReporte> createState() => _DialogoReporteState();
}

class _DialogoReporteState extends State<_DialogoReporte> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valido = _texto.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Reportar erro'),
      // Margem menor que a padrão: sobra mais largura para escrever no celular.
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      // Rola quando o teclado ocupa parte da tela.
      scrollable: true,
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('O autor e a coordenação vão ler o seu reporte.'),
            const SizedBox(height: 16),
            TextField(
              controller: _texto,
              autofocus: true,
              maxLength: 1000,
              minLines: 4,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'O que está errado?',
                hintText: 'Ex.: a data da Lei Áurea no 2º parágrafo está errada.',
                hintMaxLines: 3,
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: valido ? () => Navigator.pop(context, _texto.text.trim()) : null,
          child: const Text('Enviar'),
        ),
      ],
    );
  }
}
