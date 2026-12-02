import 'package:flutter/material.dart';
import 'package:testeapp/tema.dart';
import 'package:url_launcher/url_launcher.dart';

/// Tela "Sobre": o que é o app, como funciona, equipe e instituição.
/// Usa só as cores do tema (violeta da etapa 39) e o `AppTema.cartao`.
class Sobre extends StatelessWidget {
  const Sobre({super.key});

  static const _repositorio = 'https://github.com/abiel-sancho/microlearning';

  static const _equipe = [
    (
      nome: 'Abiel Sancho',
      papel: 'Orientando',
      iniciais: 'AS',
      github: 'abiel-sancho',
      icone: Icons.school_outlined,
    ),
    (
      nome: 'Marianny Fidelis',
      papel: 'Orientadora',
      iniciais: 'MF',
      github: 'mariannyfidelissm',
      icone: Icons.workspace_premium_outlined,
    ),
  ];

  static const _comoFunciona = [
    (
      icone: Icons.timer_outlined,
      titulo: 'Conteúdos curtos',
      texto: 'De 5 a 10 minutos, com um único objetivo de aprendizagem.',
    ),
    (
      icone: Icons.verified_outlined,
      titulo: 'Revisados por professores',
      texto: 'Cada conteúdo é avaliado por outro professor da mesma disciplina antes de ser publicado.',
    ),
    (
      icone: Icons.replay_circle_filled_outlined,
      titulo: 'Revisão espaçada',
      texto: 'As questões que você errar voltam no dia certo para reforçar o que ficou para trás.',
    ),
    (
      icone: Icons.qr_code_2_outlined,
      titulo: 'Busca por código',
      texto: 'O professor passa o código do conteúdo e você o encontra direto no Início.',
    ),
  ];

  Future<void> _abrir(BuildContext context, String endereco) async {
    final mensageiro = ScaffoldMessenger.of(context);
    var abriu = false;
    try {
      abriu = await launchUrl(Uri.parse(endereco), mode: LaunchMode.externalApplication);
    } catch (erro) {
      debugPrint('Erro ao abrir $endereco: $erro');
    }
    if (!abriu) {
      mensageiro.showSnackBar(
        SnackBar(content: Text('Não foi possível abrir $endereco')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sobre'), elevation: 0),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _cabecalho(context),
                  const SizedBox(height: 24),
                  _secao(context, 'O que é', [
                    Text(
                      'Um banco gratuito e sem limite diário de microconteúdos criados por '
                      'professores do IFCE para os alunos do ensino médio técnico. Os '
                      'conteúdos são organizados num mapa curricular: disciplina, unidade '
                      'e tópico.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  _secao(context, 'Como funciona', [
                    for (var i = 0; i < _comoFunciona.length; i++) ...[
                      if (i > 0) const SizedBox(height: 16),
                      _item(context, _comoFunciona[i]),
                    ],
                  ]),
                  const SizedBox(height: 16),
                  _secao(context, 'Equipe', [
                    for (var i = 0; i < _equipe.length; i++) ...[
                      if (i > 0) const Divider(height: 24),
                      _pessoa(context, _equipe[i]),
                    ],
                  ]),
                  const SizedBox(height: 16),
                  _secao(context, 'Instituição', [
                    _instituicao(context),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () => _abrir(context, _repositorio),
                      icon: const Icon(Icons.code),
                      label: const Text('Ver o código no GitHub'),
                    ),
                  ]),
                  const SizedBox(height: 28),
                  Text(
                    'Feito no IFCE · Campus Jaguaribe',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Faixa no topo, em degradê do violeta do tema, com o logo e o nome.
  Widget _cabecalho(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cores.primary, Color.lerp(cores.primary, Colors.black, 0.28)!],
        ),
        boxShadow: [
          BoxShadow(
            color: cores.primary.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: cores.onPrimary,
              borderRadius: BorderRadius.circular(26),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                'assets/icon/logoapp.png',
                width: 84,
                height: 84,
                semanticLabel: 'Logo do MicroLearning App',
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'MicroLearning App',
            textAlign: TextAlign.center,
            style: tema.textTheme.headlineSmall?.copyWith(
              color: cores.onPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Aprender um pouco por dia, revisar na hora certa.',
            textAlign: TextAlign.center,
            style: tema.textTheme.bodyMedium?.copyWith(
              color: cores.onPrimary.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }

  /// Cartão com o título da seção em violeta.
  Widget _secao(BuildContext context, String titulo, List<Widget> filhos) {
    final tema = Theme.of(context);
    return Container(
      decoration: AppTema.cartao(context),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            titulo,
            style: tema.textTheme.titleMedium?.copyWith(
              color: tema.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          ...filhos,
        ],
      ),
    );
  }

  /// Ícone num círculo claro do tema.
  Widget _icone(BuildContext context, IconData icone) {
    final cores = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: cores.primaryContainer, shape: BoxShape.circle),
      child: Icon(icone, size: 22, color: cores.onPrimaryContainer),
    );
  }

  Widget _item(
    BuildContext context,
    ({IconData icone, String titulo, String texto}) item,
  ) {
    final tema = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _icone(context, item.icone),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.titulo,
                  style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                item.texto,
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: tema.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pessoa(
    BuildContext context,
    ({String nome, String papel, String iniciais, String github, IconData icone}) pessoa,
  ) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    return Row(
      children: [
        CircleAvatar(
          radius: 26,
          backgroundColor: cores.primary,
          foregroundColor: cores.onPrimary,
          child: Text(pessoa.iniciais,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(pessoa.nome,
                  style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(pessoa.icone, size: 16, color: cores.primary),
                  const SizedBox(width: 4),
                  Text(pessoa.papel,
                      style: tema.textTheme.bodySmall?.copyWith(color: cores.primary)),
                ],
              ),
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _abrir(context, 'https://github.com/${pessoa.github}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.link, size: 16, color: cores.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'github.com/${pessoa.github}',
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.bodySmall?.copyWith(
                            color: cores.onSurfaceVariant,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _instituicao(BuildContext context) {
    final tema = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _icone(context, Icons.account_balance_outlined),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Instituto Federal do Ceará',
                  style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                'Campus Jaguaribe · Projeto de pesquisa',
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: tema.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
