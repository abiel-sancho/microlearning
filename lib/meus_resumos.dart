import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:testeapp/criar_conteudo.dart';
import 'package:testeapp/estado_vazio.dart';
import 'package:testeapp/resumo.dart';
import 'package:testeapp/tema.dart';

/// "Meus conteúdos": os microconteúdos de quem está logado (autor), menos os
/// arquivados, do mais recente para o mais antigo.
///
/// - Tocar abre a leitura (`Resumo`).
/// - Editar e apagar só aparecem em rascunho; o banco também só permite isso
///   (policies `microconteudos_editar_rascunho` e `microconteudos_apagar_rascunho`).
/// - Rascunho: "Enviar para revisão" (função `enviar_para_revisao`, que devolve
///   o que falta). Em revisão: "Retirar da revisão" (`retirar_da_revisao`).
///   O app nunca muda o status direto na tabela (CLAUDE.md 5.6).
/// - Rascunho devolvido pelo revisor mostra "Voltou com ajustes" e o comentário
///   (última linha de `revisoes_docentes`).
/// - Publicado: "Corrigir" (função `corrigir_publicado`, migration 12) cria uma
///   cópia em rascunho e abre o editor nela; se a correção já existe, a mesma
///   função a devolve ("Continuar correção"). A cópia mantém o autor, então a
///   original e a correção estão nesta mesma lista.
class MeusResumos extends StatefulWidget {
  const MeusResumos({super.key});

  @override
  State<MeusResumos> createState() => _MinhasState();
}

class _MinhasState extends State<MeusResumos> {
  final _supabase = Supabase.instance.client;

  late Future<List<Map<String, dynamic>>> _futuro = _carregar();

  Future<List<Map<String, dynamic>>> _carregar() async {
    final usuario = _supabase.auth.currentUser;
    if (usuario == null) return [];
    final linhas = await _supabase
        .from('microconteudos')
        .select('id, titulo, codigo, status, versao, substitui_id, topicos(codigo, titulo), '
            'revisoes_docentes(decisao, comentario, criado_em)')
        .eq('autor_id', usuario.id)
        .neq('status', 'arquivado')
        .order('atualizado_em', ascending: false);
    return List<Map<String, dynamic>>.from(linhas);
  }

  Future<void> _recarregar() async {
    final futuro = _carregar();
    setState(() => _futuro = futuro);
    await futuro;
  }

  Future<void> _abrir(Map<String, dynamic> micro) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Resumo(idMicroconteudo: micro['id'].toString()),
      ),
    );
  }

  Future<void> _editar(Map<String, dynamic> micro) async {
    final salvou = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => CriarConteudoScreen(idMicroconteudo: micro['id'] as int),
      ),
    );
    if (salvou == true && mounted) _recarregar();
  }

  Future<void> _apagar(Map<String, dynamic> micro) async {
    final correcao = micro['substitui_id'] != null;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: Text(correcao ? 'Desistir da correção?' : 'Excluir rascunho?'),
        content: Text(correcao
            ? 'A cópia em rascunho será apagada. A versão publicada continua como está.'
            : '"${micro['titulo']}" e suas questões serão apagados.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contexto, false),
            child: const Text('Não'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(contexto, true),
            child: Text('Sim', style: TextStyle(color: Theme.of(contexto).colorScheme.error)),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    try {
      // O RLS só apaga rascunho do próprio autor; as questões vão junto (cascade).
      final apagados = await _supabase
          .from('microconteudos')
          .delete()
          .eq('id', micro['id'])
          .select('id');
      if (!mounted) return;
      _mensagem(apagados.isEmpty
          ? 'Não foi possível excluir: o conteúdo não é mais rascunho.'
          : (correcao ? 'Correção descartada.' : 'Rascunho excluído.'));
      _recarregar();
    } catch (erro) {
      debugPrint('Erro ao excluir rascunho: $erro');
      _mensagem('Não foi possível excluir. Verifique sua internet e tente de novo.');
    }
  }

  // ---------------------------------------------------------------------------
  // Correção de publicado (função da migration 12)
  // ---------------------------------------------------------------------------

  /// Correção aberta (rascunho ou em revisão) deste publicado, se houver.
  Map<String, dynamic>? _correcaoDe(Map<String, dynamic> publicado, List<Map<String, dynamic>> lista) {
    for (final m in lista) {
      if (m['substitui_id'] == publicado['id']) return m;
    }
    return null;
  }

  Future<void> _corrigir(Map<String, dynamic> micro, {required bool jaExiste}) async {
    if (!jaExiste) {
      final confirmar = await _confirmar(
        titulo: 'Corrigir conteúdo publicado?',
        texto: 'Será criada uma cópia em rascunho de "${micro['titulo']}". '
            'A versão publicada continua visível aos alunos até a correção ser aprovada '
            'na revisão.',
        acao: 'Corrigir',
      );
      if (confirmar != true || !mounted) return;
    }

    try {
      // Devolve o id da cópia (nova ou a que já estava aberta).
      final id = await _supabase.rpc(
        'corrigir_publicado',
        params: {'p_microconteudo': micro['id']},
      );
      if (!mounted) return;
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (context) => CriarConteudoScreen(idMicroconteudo: id as int),
        ),
      );
      // Recarrega mesmo sem salvar: a cópia já foi criada.
      if (mounted) _recarregar();
    } catch (erro) {
      debugPrint('Erro ao abrir a correção: $erro');
      _mensagem(_traduzirErro(erro, 'Não foi possível abrir a correção.'));
    }
  }

  // ---------------------------------------------------------------------------
  // Fluxo de revisão (funções da migration 7)
  // ---------------------------------------------------------------------------

  Future<void> _enviarParaRevisao(Map<String, dynamic> micro) async {
    final confirmar = await _confirmar(
      titulo: 'Enviar para revisão?',
      texto: 'Um colega da disciplina vai avaliar "${micro['titulo']}". '
          'Enquanto estiver em revisão, o conteúdo fica travado para edição.',
      acao: 'Enviar',
    );
    if (confirmar != true || !mounted) return;

    try {
      // O banco confere os obrigatórios e as questões. Lista vazia = enviado;
      // com itens, nada mudou e a lista diz o que falta.
      final resposta = await _supabase.rpc(
        'enviar_para_revisao',
        params: {'p_microconteudo': micro['id']},
      );
      if (!mounted) return;
      final falta = [for (final item in (resposta as List? ?? const [])) item.toString()];
      if (falta.isEmpty) {
        _mensagem('Enviado para revisão!');
        _recarregar();
      } else {
        _mostrarFalta(micro, falta);
      }
    } catch (erro) {
      debugPrint('Erro ao enviar para revisão: $erro');
      _mensagem(_traduzirErro(erro, 'Não foi possível enviar para revisão.'));
    }
  }

  Future<void> _retirarDaRevisao(Map<String, dynamic> micro) async {
    final confirmar = await _confirmar(
      titulo: 'Retirar da revisão?',
      texto: '"${micro['titulo']}" volta a ser rascunho e você poderá editá-lo de novo.',
      acao: 'Retirar',
    );
    if (confirmar != true || !mounted) return;

    try {
      await _supabase.rpc(
        'retirar_da_revisao',
        params: {'p_microconteudo': micro['id']},
      );
      if (!mounted) return;
      _mensagem('Retirado da revisão. O conteúdo voltou a ser rascunho.');
      _recarregar();
    } catch (erro) {
      debugPrint('Erro ao retirar da revisão: $erro');
      _mensagem(_traduzirErro(erro, 'Não foi possível retirar da revisão.'));
    }
  }

  Future<bool?> _confirmar({
    required String titulo,
    required String texto,
    required String acao,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contexto, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(contexto, true),
            child: Text(acao),
          ),
        ],
      ),
    );
  }

  /// Lista do que falta, devolvida por `enviar_para_revisao`.
  Future<void> _mostrarFalta(Map<String, dynamic> micro, List<String> falta) async {
    final editar = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Ainda falta completar'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('O conteúdo continua como rascunho. Complete:'),
              const SizedBox(height: 8),
              for (final item in falta)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('• $item'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contexto, false),
            child: const Text('Fechar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(contexto, true),
            child: const Text('Editar agora'),
          ),
        ],
      ),
    );
    if (editar == true && mounted) _editar(micro);
  }

  /// Última revisão do conteúdo, se o revisor devolveu com ajustes e o
  /// conteúdo ainda é rascunho. Senão, null.
  Map<String, dynamic>? _ajustesPendentes(Map<String, dynamic> micro) {
    if (micro['status'] != 'rascunho') return null;
    final revisoes = [
      for (final r in (micro['revisoes_docentes'] as List? ?? const []))
        Map<String, dynamic>.from(r as Map),
    ];
    if (revisoes.isEmpty) return null;
    revisoes.sort((a, b) =>
        (b['criado_em'] as String? ?? '').compareTo(a['criado_em'] as String? ?? ''));
    final ultima = revisoes.first;
    return ultima['decisao'] == 'ajustes' ? ultima : null;
  }

  Future<void> _mostrarComentario(Map<String, dynamic> revisao) {
    final data = DateTime.tryParse(revisao['criado_em'] as String? ?? '')?.toLocal();
    final quando = data == null
        ? ''
        : ' em ${data.day.toString().padLeft(2, '0')}/'
            '${data.month.toString().padLeft(2, '0')}/${data.year}';
    return showDialog<void>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Voltou com ajustes'),
        content: SingleChildScrollView(
          child: Text('Comentário do revisor$quando:\n\n'
              '${(revisao['comentario'] as String?) ?? '(sem comentário)'}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contexto),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  /// As funções do banco já falam português (raise exception); erro de
  /// conexão ou outro qualquer vira uma mensagem genérica.
  String _traduzirErro(Object erro, String padrao) {
    if (erro is PostgrestException && erro.code == 'P0001') return erro.message;
    return '$padrao Verifique sua internet e tente de novo.';
  }

  void _mensagem(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('Meus conteúdos'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _futuro,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            debugPrint('Erro ao carregar meus conteúdos: ${snapshot.error}');
            return _aviso('Não foi possível carregar seus conteúdos.\n'
                'Verifique sua internet e tente de novo.', comBotao: true);
          }
          final lista = snapshot.data ?? const [];

          return RefreshIndicator(
            onRefresh: _recarregar,
            child: lista.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 80),
                      EstadoVazio(
                        icone: Icons.edit_note,
                        titulo: 'Crie seu primeiro microconteúdo',
                        texto: 'Use "Inserir microconteúdo" no menu ou "Criar microconteúdo" '
                            'na folha de um tópico.',
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    itemCount: lista.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, i) => _cartao(context, lista[i], lista),
                  ),
          );
        },
      ),
    );
  }

  /// Cartão no mesmo estilo de antes (AppTema.cartao), agora com tópico e status.
  Widget _cartao(BuildContext context, Map<String, dynamic> micro,
      List<Map<String, dynamic>> lista) {
    final tema = Theme.of(context);
    final detalhe = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.onSurfaceVariant,
    );
    final topico = micro['topicos'] as Map<String, dynamic>?;
    final rascunho = micro['status'] == 'rascunho';
    final emRevisao = micro['status'] == 'em_revisao';
    final publicado = micro['status'] == 'publicado';
    final ajustes = _ajustesPendentes(micro);
    // Correção aberta: o código da original (que está na mesma lista). Depois
    // de aprovada, a nova versão é um publicado comum (a original foi arquivada).
    final correcao = micro['substitui_id'] != null && !publicado;
    final original = correcao
        ? lista.where((m) => m['id'] == micro['substitui_id']).firstOrNull
        : null;
    final correcaoAberta = publicado ? _correcaoDe(micro, lista) : null;

    return GestureDetector(
      onTap: () => _abrir(micro),
      child: Container(
        decoration: AppTema.cartao(context),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (micro['titulo'] as String?) ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    topico == null ? '' : '${topico['codigo']} · ${topico['titulo']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: detalhe,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    correcao
                        ? 'Correção de ${(original?['codigo'] as String?) ?? 'um publicado'} · '
                            'versão ${micro['versao']} · '
                            '${_rotuloStatus(micro['status'] as String?)}'
                        : '${(micro['codigo'] as String?) ?? 'sem código'} · '
                            '${_rotuloStatus(micro['status'] as String?)}',
                    style: detalhe,
                  ),
                  if (correcaoAberta != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      correcaoAberta['status'] == 'em_revisao'
                          ? 'Correção em revisão'
                          : 'Correção em andamento',
                      style: detalhe,
                    ),
                  ],
                  if (ajustes != null) ...[
                    const SizedBox(height: 6),
                    ActionChip(
                      avatar: Icon(Icons.feedback_outlined,
                          size: 18, color: tema.colorScheme.error),
                      label: const Text('Voltou com ajustes · ver comentário'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _mostrarComentario(ajustes),
                    ),
                  ],
                ],
              ),
            ),
            if (rascunho) ...[
              IconButton(
                tooltip: 'Enviar para revisão',
                icon: const Icon(Icons.send_outlined),
                color: tema.colorScheme.primary,
                onPressed: () => _enviarParaRevisao(micro),
              ),
              IconButton(
                tooltip: 'Editar rascunho',
                icon: const Icon(Icons.edit_outlined),
                color: tema.colorScheme.primary,
                onPressed: () => _editar(micro),
              ),
              IconButton(
                tooltip: correcao ? 'Desistir da correção' : 'Excluir rascunho',
                icon: const Icon(Icons.delete_outline),
                color: tema.colorScheme.error,
                onPressed: () => _apagar(micro),
              ),
            ],
            if (emRevisao)
              IconButton(
                tooltip: 'Retirar da revisão',
                icon: const Icon(Icons.undo),
                color: tema.colorScheme.primary,
                onPressed: () => _retirarDaRevisao(micro),
              ),
            // Correção já em revisão fica travada: nada a abrir aqui.
            if (publicado && correcaoAberta?['status'] != 'em_revisao')
              IconButton(
                tooltip: correcaoAberta == null ? 'Corrigir' : 'Continuar correção',
                icon: const Icon(Icons.edit_note),
                color: tema.colorScheme.primary,
                onPressed: () => _corrigir(micro, jaExiste: correcaoAberta != null),
              ),
          ],
        ),
      ),
    );
  }

  String _rotuloStatus(String? status) => switch (status) {
        'rascunho' => 'Rascunho',
        'em_revisao' => 'Em revisão',
        'publicado' => 'Publicado',
        _ => status ?? '',
      };

  Widget _aviso(String texto, {bool comBotao = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(texto, textAlign: TextAlign.center),
            if (comBotao) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _recarregar, child: const Text('Tentar de novo')),
            ],
          ],
        ),
      ),
    );
  }
}
