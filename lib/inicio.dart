import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:testeapp/cores_disciplina.dart';
import 'package:testeapp/icones_disciplina.dart';
import 'package:testeapp/disciplinas.dart';
import 'package:testeapp/login.dart';
import 'package:testeapp/painel_revisoes.dart';
import 'package:testeapp/reportes_erro.dart';
import 'package:testeapp/resumo.dart';
import 'package:testeapp/revisoes_pendentes.dart';
import 'package:testeapp/topicos.dart';

class InicioScreen extends StatefulWidget {
  const InicioScreen({super.key});

  @override
  State<InicioScreen> createState() => _InicioScreenState();
}

class _InicioScreenState extends State<InicioScreen> {
  final _supabase = Supabase.instance.client;
  late final User? _usuario = _supabase.auth.currentUser;

  // Revisão espaçada (SM-2): questões vencidas hoje, pela função
  // `total_revisoes_de_hoje()`. Nulo enquanto carrega ou se falhar.
  int? _revisoesHoje;

  // Busca por código (CLAUDE.md 5.2): microconteúdo ou tópico.
  final _codigoController = TextEditingController();
  bool _buscando = false;

  // Dados da tabela perfis (fonte oficial do nome e do papel).
  String? _nomePerfil;
  String? _papel;

  // Revisão por pares (professor e admin): quantos aguardam e quantos atrasados.
  // Não confundir com as revisões espaçadas (SM-2) acima.
  int? _aguardandoRevisao;
  int _atrasadas = 0;
  // Admin: atrasadas ou sem colega na disciplina (migration 13, M4.1).
  int _paraCoordenacao = 0;
  // Enquanto a contagem da fila recarrega (etapa 51): marca "atualizando…".
  bool _atualizandoFila = false;

  // Reportes de erro abertos (professor: dos próprios conteúdos; admin: todos).
  int? _reportesAbertos;

  // "Minhas disciplinas" (etapa 36): professor, as vinculadas a ele; aluno e
  // admin, as que já estudaram (responderam questões). Nulo enquanto carrega.
  List<Map<String, dynamic>>? _minhasDisciplinas;

  bool get _revisaConteudo => _papel == 'professor' || _papel == 'admin';

  @override
  void initState() {
    super.initState();
    _carregarPerfil();
    _carregarRevisoesHoje();
  }

  @override
  void dispose() {
    _codigoController.dispose();
    super.dispose();
  }

  /// Ajeita o que foi digitado: maiúsculas, espaço/ponto/sublinhado viram
  /// hífen e unidade/tópico ganham o zero à esquerda ("his 3 4 2" →
  /// "HIS-03-04-2"). Devolve nulo se não tiver o formato de código.
  static String? _normalizarCodigo(String texto) {
    final limpo = texto
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[\s._]+'), '-')
        .replaceAll(RegExp(r'-+'), '-');
    final partes = RegExp(r'^([A-Z]{3})-(\d{1,2})-(\d{1,2})(?:-(\d+))?$').firstMatch(limpo);
    if (partes == null) return null;
    final topico =
        '${partes[1]}-${partes[2]!.padLeft(2, '0')}-${partes[3]!.padLeft(2, '0')}';
    final seq = partes[4];
    return seq == null ? topico : '$topico-${int.parse(seq)}';
  }

  /// Código de microconteúdo (SIGLA-UU-TT-N) abre a leitura; código de tópico
  /// (SIGLA-UU-TT) abre os tópicos da disciplina. O RLS vale normalmente:
  /// o aluno só encontra conteúdo publicado.
  Future<void> _buscarCodigo() async {
    if (_buscando) return;
    final mensageiro = ScaffoldMessenger.of(context);
    final codigo = _normalizarCodigo(_codigoController.text);
    if (codigo == null) {
      mensageiro.showSnackBar(const SnackBar(
        content: Text('O código tem o formato HIS-03-04-2 (conteúdo) ou HIS-03-04 (tópico).'),
      ));
      return;
    }
    _codigoController.text = codigo;
    final ehTopico = codigo.split('-').length == 3;

    setState(() => _buscando = true);
    try {
      if (ehTopico) {
        final topico = await _supabase
            .from('topicos')
            .select('id, unidades(disciplina_id)')
            .eq('codigo', codigo)
            .maybeSingle();
        if (!mounted) return;
        final idDisciplina = (topico?['unidades'] as Map?)?['disciplina_id'];
        if (idDisciplina == null) {
          mensageiro.showSnackBar(SnackBar(
            content: Text('Nenhum tópico com o código $codigo. Confira com seu professor.'),
          ));
          return;
        }
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => Topicos(idDisciplina: idDisciplina.toString()),
          ),
        );
      } else {
        // Arquivado não conta (o código é único entre os não arquivados).
        final micro = await _supabase
            .from('microconteudos')
            .select('id')
            .eq('codigo', codigo)
            .neq('status', 'arquivado')
            .maybeSingle();
        if (!mounted) return;
        if (micro == null) {
          // O aluno não enxerga arquivados (RLS): a função da migration 12
          // diz só se o código existiu (CLAUDE.md 5.9).
          final indisponivel = await _codigoArquivado(codigo);
          if (!mounted) return;
          mensageiro.showSnackBar(SnackBar(
            content: Text(indisponivel
                ? 'Conteúdo indisponível: o conteúdo $codigo foi retirado pela coordenação.'
                : 'Nenhum conteúdo disponível com o código $codigo. '
                    'Confira com seu professor.'),
          ));
          return;
        }
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => Resumo(idMicroconteudo: micro['id'].toString()),
          ),
        );
      }
      // Ao voltar, o aluno pode ter respondido questões.
      if (mounted) _carregarRevisoesHoje();
    } catch (erro, pilha) {
      debugPrint('Erro na busca por código: $erro\n$pilha');
      if (!mounted) return;
      mensageiro.showSnackBar(const SnackBar(
        content: Text('Não foi possível buscar agora. Verifique a conexão.'),
      ));
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  /// true se o código só existe em conteúdo arquivado (`situacao_do_codigo`).
  /// Erro na consulta: false (cai na mensagem de "nenhum conteúdo").
  Future<bool> _codigoArquivado(String codigo) async {
    try {
      final situacao = await _supabase.rpc(
        'situacao_do_codigo',
        params: {'p_codigo': codigo},
      );
      return situacao == 'indisponivel';
    } catch (erro, pilha) {
      debugPrint('Erro ao consultar a situação do código: $erro\n$pilha');
      return false;
    }
  }

  /// Conta as questões vencidas hoje (revisão espaçada, SM-2).
  Future<void> _carregarRevisoesHoje() async {
    if (_usuario == null) return;
    try {
      final total = await _supabase.rpc('total_revisoes_de_hoje') as int?;
      if (!mounted) return;
      setState(() => _revisoesHoje = total ?? 0);
    } catch (erro, pilha) {
      // Sem a contagem, o cartão aparece sem o número.
      debugPrint('Erro ao contar as revisões de hoje: $erro\n$pilha');
    }
  }

  Future<void> _irParaRevisoesDeHoje() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const PainelRevisoes()),
    );
    if (mounted) _carregarRevisoesHoje();
  }

  Future<void> _carregarPerfil() async {
    final usuario = _usuario;
    if (usuario == null) return;
    try {
      final perfil = await _supabase
          .from('perfis')
          .select('nome, papel')
          .eq('id', usuario.id)
          .maybeSingle();
      if (!mounted || perfil == null) return;
      setState(() {
        _nomePerfil = perfil['nome'] as String?;
        _papel = perfil['papel'] as String?;
      });
      _carregarFilaRevisao();
      _carregarReportes();
      _carregarMinhasDisciplinas();
    } catch (erro, pilha) {
      // Sem o perfil, a tela continua funcionando com o nome do cadastro.
      debugPrint('Erro ao carregar o perfil: $erro\n$pilha');
    }
  }

  /// "Minhas disciplinas": professor, as de `professor_disciplinas`; aluno e
  /// admin, as das últimas questões respondidas (a mais recente primeiro).
  Future<void> _carregarMinhasDisciplinas() async {
    final usuario = _usuario;
    if (usuario == null) return;
    try {
      final lista = <Map<String, dynamic>>[];
      if (_papel == 'professor') {
        final linhas = await _supabase
            .from('professor_disciplinas')
            .select('disciplinas(id, sigla, nome)')
            .eq('professor_id', usuario.id);
        for (final l in linhas) {
          final d = l['disciplinas'];
          if (d is Map) lista.add(Map<String, dynamic>.from(d));
        }
        lista.sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
      } else {
        // 1) Microconteúdos das últimas respostas. De `questoes` só vem
        //    `microconteudo_id`, uma das colunas liberadas pela migration 10.
        final respostas = await _supabase
            .from('respostas')
            .select('questoes(microconteudo_id)')
            .eq('aluno_id', usuario.id)
            .order('respondida_em', ascending: false)
            .limit(300);
        final micros = <int>[];
        for (final r in respostas) {
          final id = (r['questoes'] as Map?)?['microconteudo_id'] as int?;
          if (id != null && !micros.contains(id)) micros.add(id);
        }
        // 2) Disciplina de cada microconteúdo, na ordem do mais recente.
        if (micros.isNotEmpty) {
          final linhas = await _supabase
              .from('microconteudos')
              .select('id, topicos(unidades(disciplinas(id, sigla, nome)))')
              .inFilter('id', micros);
          final disciplinaDoMicro = <int, Map<String, dynamic>>{};
          for (final m in linhas) {
            final d = m['topicos']?['unidades']?['disciplinas'];
            if (d is Map) disciplinaDoMicro[m['id'] as int] = Map<String, dynamic>.from(d);
          }
          for (final id in micros) {
            final d = disciplinaDoMicro[id];
            if (d != null && !lista.any((x) => x['id'] == d['id'])) lista.add(d);
          }
        }
      }
      if (!mounted) return;
      setState(() => _minhasDisciplinas = lista);
    } catch (erro, pilha) {
      // Sem a lista, o cartão mostra só o caminho por "Ir para Disciplinas".
      debugPrint('Erro ao carregar minhas disciplinas: $erro\n$pilha');
      if (mounted) setState(() => _minhasDisciplinas = const []);
    }
  }

  /// Abre direto as unidades e tópicos da disciplina.
  Future<void> _abrirDisciplina(Map<String, dynamic> disciplina) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Topicos(
          idDisciplina: disciplina['id'].toString(),
          sigla: disciplina['sigla'] as String?,
        ),
      ),
    );
    // Igual ao "Ir para Disciplinas": pode ter estudado ou revisado. O perfil
    // é relido porque o nome pode ter mudado em Configurações (etapa 51); ele
    // recarrega também a fila, os reportes e as minhas disciplinas.
    if (mounted) {
      _carregarRevisoesHoje();
      _carregarPerfil();
    }
  }

  /// Conta a fila de revisão por pares (função `revisoes_pendentes()`).
  Future<void> _carregarFilaRevisao() async {
    if (!_revisaConteudo) return;
    setState(() => _atualizandoFila = true);
    try {
      final linhas = await _supabase.rpc('revisoes_pendentes') as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _atualizandoFila = false;
        _aguardandoRevisao = linhas.length;
        _atrasadas = linhas.where((l) => (l as Map)['atrasada'] == true).length;
        _paraCoordenacao =
            linhas.where((l) => (l as Map)['para_coordenacao'] == true).length;
      });
    } catch (erro, pilha) {
      // Sem a contagem, o cartão aparece sem o número.
      debugPrint('Erro ao contar a fila de revisão: $erro\n$pilha');
      if (mounted) setState(() => _atualizandoFila = false);
    }
  }

  /// Conta os reportes abertos que o professor (autor) ou o admin deve ver.
  Future<void> _carregarReportes() async {
    if (!_revisaConteudo) return;
    try {
      final List linhas;
      if (_papel == 'admin') {
        linhas = await _supabase.from('reportes_erro').select('id').eq('status', 'aberto');
      } else {
        linhas = await _supabase
            .from('reportes_erro')
            .select('id, microconteudos!inner(autor_id)')
            .eq('status', 'aberto')
            .eq('microconteudos.autor_id', _usuario!.id);
      }
      if (!mounted) return;
      setState(() => _reportesAbertos = linhas.length);
    } catch (erro, pilha) {
      // Sem a contagem, o cartão aparece sem o número.
      debugPrint('Erro ao contar os reportes: $erro\n$pilha');
    }
  }

  Future<void> _irParaReportes() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => ReportesErro(ehAdmin: _papel == 'admin')),
    );
    if (mounted) _carregarReportes();
  }

  Future<void> _irParaRevisoes() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const RevisoesPendentes()),
    );
    if (mounted) _carregarFilaRevisao();
  }

  /// Nome do perfil; se não carregou, o nome enviado no cadastro.
  String get _nome {
    final doPerfil = _nomePerfil?.trim();
    if (doPerfil != null && doPerfil.isNotEmpty) return doPerfil;
    final username = _usuario?.userMetadata?['username'];
    return username is String ? username.trim() : '';
  }

  String? get _rotuloPapel => switch (_papel) {
        'aluno' => 'Aluno',
        'professor' => 'Professor',
        'admin' => 'Coordenação',
        _ => null,
      };

  IconData get _iconePapel => switch (_papel) {
        'professor' => Icons.school,
        'admin' => Icons.shield,
        _ => Icons.backpack,
      };

  /// Foto do usuário (metadados do Auth). Lida na hora: pode ter mudado em
  /// Configurações ou no menu lateral.
  String? get _urlFoto {
    final url = _supabase.auth.currentUser?.userMetadata?['avatar_url'];
    return url is String && url.isNotEmpty ? url : null;
  }

  Future<void> _irParaDisciplinas() async {
    if (_usuario == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Usuário não logado. Faça login primeiro.')),
      );
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        // Nome usado pelo atalho "Ir para Disciplinas" (questoes_aluno.dart).
        settings: const RouteSettings(name: 'disciplinas'),
        builder: (context) => Disciplinas(),
      ),
    );

    // Ao voltar, o aluno pode ter respondido questões: atualiza as revisões.
    // O professor pode ter revisado pelo menu: atualiza a contagem.
    // O perfil é relido porque o nome pode ter mudado em Configurações (etapa
    // 51); ele recarrega também a fila, os reportes e as minhas disciplinas.
    if (mounted) {
      _carregarRevisoesHoje();
      _carregarPerfil();
    }
  }

  /// Encerra a sessão e volta ao login, limpando a pilha de telas
  /// (o "voltar" não retorna para dentro do app).
  Future<void> _sair() async {
    try {
      await _supabase.auth.signOut();
    } catch (erro, pilha) {
      debugPrint('Erro ao sair: $erro\n$pilha');
    }
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => const Login()),
      (rota) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Início'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sair',
            onPressed: _sair,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _topo(context),
          const SizedBox(height: 24),
          _cartaoMinhasDisciplinas(context),
          const SizedBox(height: 24),
          _cartaoRevisoesDeHoje(context),
          const SizedBox(height: 24),
          _cartaoBuscaCodigo(context),
          const SizedBox(height: 24),
          if (_revisaConteudo) ...[
            _cartaoRevisaoPorPares(context),
            const SizedBox(height: 24),
            _cartaoReportes(context),
            const SizedBox(height: 24),
          ],
          ElevatedButton(
            onPressed: _irParaDisciplinas,
            child: const Text('Ir para Disciplinas'),
          ),
        ],
      ),
    );
  }

  /// Quadrado roxo com a inicial do nome, no lugar da foto.
  Widget _inicialDoNome(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    return ColoredBox(
      color: cores.primary,
      child: Center(
        child: _nome.isEmpty
            ? Icon(Icons.person, size: 36, color: cores.onPrimary)
            : Text(
                _nome.characters.first.toUpperCase(),
                style: tema.textTheme.headlineMedium?.copyWith(color: cores.onPrimary),
              ),
      ),
    );
  }

  /// Topo da tela: foto (ou inicial do nome), saudação e etiqueta do papel.
  Widget _topo(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final rotuloPapel = _rotuloPapel;
    final urlFoto = _urlFoto;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cores.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          // Sem foto, ou se ela não carregar, aparece a inicial do nome.
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox.square(
                dimension: 72,
                child: urlFoto == null
                    ? _inicialDoNome(context)
                    : Image.network(
                        urlFoto,
                        fit: BoxFit.cover,
                        errorBuilder: (context, erro, _) {
                          debugPrint('Erro ao carregar a foto: $erro');
                          return _inicialDoNome(context);
                        },
                      ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _nome.isEmpty ? 'Olá!' : 'Olá,',
                  style: tema.textTheme.bodyLarge?.copyWith(color: cores.onPrimaryContainer),
                ),
                if (_nome.isNotEmpty)
                  Text(
                    _nome,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.titleLarge?.copyWith(
                      color: cores.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (rotuloPapel != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: cores.primary,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_iconePapel, size: 16, color: cores.onPrimary),
                        const SizedBox(width: 6),
                        Text(
                          rotuloPapel,
                          style: tema.textTheme.labelLarge?.copyWith(color: cores.onPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Cartão "Minhas disciplinas": atalhos coloridos que abrem as unidades.
  Widget _cartaoMinhasDisciplinas(BuildContext context) {
    final tema = Theme.of(context);
    final lista = _minhasDisciplinas;
    final ehProfessor = _papel == 'professor';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bookmark_outline, color: tema.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text('Minhas disciplinas', style: tema.textTheme.titleMedium)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              ehProfessor ? 'As disciplinas em que você atua.' : 'As que você estudou por último.',
              style: tema.textTheme.bodySmall?.copyWith(color: tema.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (lista == null)
              const Center(child: CircularProgressIndicator())
            else if (lista.isEmpty)
              Text(ehProfessor
                  ? 'Você ainda não está vinculado a nenhuma disciplina.'
                  : 'As disciplinas que você estudar aparecem aqui. '
                      'Comece por "Ir para Disciplinas".')
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final d in lista) _atalhoDisciplina(context, d)],
              ),
          ],
        ),
      ),
    );
  }

  /// Atalho de uma disciplina, na cor dela (etapa 35). Fundo e texto são o par
  /// primaryContainer / onPrimaryContainer, com contraste garantido.
  Widget _atalhoDisciplina(BuildContext context, Map<String, dynamic> disciplina) {
    final cores = esquemaDaDisciplina(disciplina['sigla']) ?? Theme.of(context).colorScheme;
    return Material(
      color: cores.primaryContainer,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _abrirDisciplina(disciplina),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(iconeDaDisciplina(disciplina), size: 20, color: cores.onPrimaryContainer),
              const SizedBox(width: 8),
              Text(
                (disciplina['nome'] ?? '').toString(),
                style: TextStyle(color: cores.onPrimaryContainer, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Cartão da revisão espaçada (SM-2): quantas questões vencem hoje.
  Widget _cartaoRevisoesDeHoje(BuildContext context) {
    final tema = Theme.of(context);
    final n = _revisoesHoje;
    final texto = n == null
        ? 'Questões que você errou voltam aqui no dia certo.'
        : n == 0
            ? 'Nenhuma revisão para hoje.'
            : n == 1
                ? '1 questão para revisar hoje'
                : '$n questões para revisar hoje';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event_repeat, color: tema.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Revisões de hoje', style: tema.textTheme.titleMedium),
                ),
                if (n != null && n > 0) Badge(label: Text('$n')),
              ],
            ),
            const SizedBox(height: 8),
            Text(texto),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                onPressed: _irParaRevisoesDeHoje,
                child: const Text('Abrir'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Cartão "Tem um código?": o professor passa o código e o aluno digita aqui.
  Widget _cartaoBuscaCodigo(BuildContext context) {
    final tema = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.qr_code_2, color: tema.colorScheme.primary),
                const SizedBox(width: 8),
                Text('Tem um código?', style: tema.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _codigoController,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _buscarCodigo(),
              decoration: InputDecoration(
                hintText: 'Ex.: HIS-03-04-2',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: _buscando
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        tooltip: 'Buscar',
                        icon: const Icon(Icons.search),
                        onPressed: _buscarCodigo,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Cartão dos reportes de erro, só para professor e admin.
  Widget _cartaoReportes(BuildContext context) {
    final tema = Theme.of(context);
    final n = _reportesAbertos;
    final texto = n == null
        ? (_papel == 'admin'
            ? 'Erros apontados nos conteúdos.'
            : 'Erros apontados nos seus conteúdos.')
        : n == 0
            ? 'Nenhum reporte aberto.'
            : n == 1
                ? '1 reporte aberto'
                : '$n reportes abertos';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.flag_outlined, color: tema.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Reportes de erro', style: tema.textTheme.titleMedium),
                ),
                if (n != null && n > 0) Badge(label: Text('$n')),
              ],
            ),
            const SizedBox(height: 8),
            Text(texto),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                onPressed: _irParaReportes,
                child: const Text('Ver'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Cartão da revisão por pares, só para professor e admin.
  Widget _cartaoRevisaoPorPares(BuildContext context) {
    final tema = Theme.of(context);
    final n = _aguardandoRevisao;
    final texto = n == null
        ? 'Conteúdos de colegas aguardando a sua avaliação.'
        : n == 0
            ? 'Nenhum conteúdo aguardando revisão.'
            : n == 1
                ? '1 conteúdo aguardando revisão'
                : '$n conteúdos aguardando revisão';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.rate_review_outlined, color: tema.colorScheme.primary),
                const SizedBox(width: 8),
                Text('Revisão por pares', style: tema.textTheme.titleMedium),
                const Spacer(),
                // Mostra que a contagem está sendo recarregada (etapa 51).
                if (_atualizandoFila) ...[
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'atualizando…',
                    style: tema.textTheme.labelSmall?.copyWith(
                      color: tema.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(texto),
            // Admin: o que é da coordenação (atrasadas ou sem colega).
            // Professor: as atrasadas, como antes.
            if (_papel == 'admin' && _paraCoordenacao > 0)
              Text(
                '$_paraCoordenacao para a coordenação',
                style: TextStyle(color: tema.colorScheme.error),
              )
            else if (_papel != 'admin' && _atrasadas > 0)
              Text(
                _atrasadas == 1 ? '1 atrasada (mais de 7 dias)' : '$_atrasadas atrasadas (mais de 7 dias)',
                style: TextStyle(color: tema.colorScheme.error),
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                onPressed: _irParaRevisoes,
                child: const Text('Revisar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
