import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:testeapp/login.dart';
import 'package:testeapp/sobre.dart';
import 'package:testeapp/tema.dart';

/// Configurações da conta: foto, nome, e-mail, sair e "Sobre".
///
/// - Foto: bucket `avatars`, um arquivo por usuário (migration 6); a URL fica
///   em `user_metadata.avatar_url`, que o menu lateral também lê.
/// - Nome: `perfis.nome`. O app só pode atualizar essa coluna e só no próprio
///   perfil (`grant update (nome)` e policy `perfis_atualizar_proprio`,
///   migration 2). O papel não muda por aqui.
class Configuracoes extends StatefulWidget {
  const Configuracoes({super.key});

  @override
  State<Configuracoes> createState() => _ConfiguracoesState();
}

class _ConfiguracoesState extends State<Configuracoes> {
  final _supabase = Supabase.instance.client;
  final _picker = ImagePicker();

  Uint8List? _fotoLocal; // prévia enquanto envia
  String? _avatarUrl;
  bool _enviandoFoto = false;

  String? _nome;
  String? _papel;
  bool _carregando = true;

  User? get _usuario => _supabase.auth.currentUser;

  @override
  void initState() {
    super.initState();
    final url = _usuario?.userMetadata?['avatar_url'];
    if (url is String && url.isNotEmpty) _avatarUrl = url;
    _carregarPerfil();
  }

  // ---------------------------------------------------------------------------
  // Dados
  // ---------------------------------------------------------------------------

  Future<void> _carregarPerfil() async {
    final usuario = _usuario;
    if (usuario == null) return;
    try {
      final perfil = await _supabase
          .from('perfis')
          .select('nome, papel')
          .eq('id', usuario.id)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _nome = perfil?['nome'] as String?;
        _papel = perfil?['papel'] as String?;
        _carregando = false;
      });
    } catch (erro, pilha) {
      debugPrint('Erro ao carregar o perfil: $erro\n$pilha');
      if (mounted) setState(() => _carregando = false);
    }
  }

  /// Nome do perfil; se não carregou, o nome enviado no cadastro.
  String get _nomeExibido {
    final doPerfil = _nome?.trim();
    if (doPerfil != null && doPerfil.isNotEmpty) return doPerfil;
    final username = _usuario?.userMetadata?['username'];
    return username is String && username.trim().isNotEmpty ? username.trim() : 'Sem nome';
  }

  String get _rotuloPapel => switch (_papel) {
        'professor' => 'Professor',
        'admin' => 'Coordenação',
        _ => 'Aluno',
      };

  IconData get _iconePapel => switch (_papel) {
        'professor' => Icons.co_present_outlined,
        'admin' => Icons.admin_panel_settings_outlined,
        _ => Icons.school_outlined,
      };

  String get _iniciais {
    final partes = _nomeExibido.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (partes.isEmpty) return '?';
    final primeira = partes.first[0];
    final ultima = partes.length > 1 ? partes.last[0] : '';
    return (primeira + ultima).toUpperCase();
  }

  // ---------------------------------------------------------------------------
  // Ações
  // ---------------------------------------------------------------------------

  Future<void> _trocarFoto() async {
    final usuario = _usuario;
    if (usuario == null || _enviandoFoto) return;

    final XFile? escolhida;
    try {
      escolhida = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
    } catch (erro) {
      debugPrint('Erro ao escolher a foto: $erro');
      _mensagem('Não foi possível abrir as imagens.');
      return;
    }
    if (escolhida == null) return;

    // Funciona na web e no celular (não depende de File/path).
    final bytes = await escolhida.readAsBytes();
    setState(() {
      _fotoLocal = bytes;
      _enviandoFoto = true;
    });

    try {
      // Tipo da imagem: primeiro pelo mimeType, depois pelo nome.
      var tipo = escolhida.mimeType ?? '';
      if (!tipo.startsWith('image/')) {
        var ext = escolhida.name.split('.').last.toLowerCase();
        if (ext == 'jpg') ext = 'jpeg';
        const permitidos = ['jpeg', 'png', 'webp', 'gif'];
        tipo = 'image/${permitidos.contains(ext) ? ext : 'jpeg'}';
      }

      final caminho = '${usuario.id}/avatar';
      await _supabase.storage.from('avatars').uploadBinary(
            caminho,
            bytes,
            fileOptions: FileOptions(upsert: true, contentType: tipo),
          );

      // O "?v=" evita que o Flutter mostre a imagem antiga em cache.
      final url = '${_supabase.storage.from('avatars').getPublicUrl(caminho)}'
          '?v=${DateTime.now().millisecondsSinceEpoch}';
      await _supabase.auth.updateUser(UserAttributes(data: {'avatar_url': url}));

      if (!mounted) return;
      setState(() {
        _avatarUrl = url;
        _fotoLocal = null;
        _enviandoFoto = false;
      });
      _mensagem('Foto de perfil atualizada!');
    } catch (erro) {
      debugPrint('Erro ao enviar foto: $erro');
      if (!mounted) return;
      setState(() {
        _fotoLocal = null;
        _enviandoFoto = false;
      });
      _mensagem('Não foi possível enviar a foto.');
    }
  }

  Future<void> _trocarNome() async {
    final usuario = _usuario;
    if (usuario == null) return;

    final novo = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoNome(atual: _nome ?? ''),
    );
    if (novo == null || novo == _nome?.trim() || !mounted) return;

    try {
      // RLS: só o próprio perfil; grant: só a coluna nome.
      final linhas = await _supabase
          .from('perfis')
          .update({'nome': novo})
          .eq('id', usuario.id)
          .select('nome');
      if (!mounted) return;
      if (linhas.isEmpty) {
        _mensagem('Não foi possível alterar o nome.');
        return;
      }
      setState(() => _nome = linhas.first['nome'] as String?);
      _mensagem('Nome atualizado!');
    } catch (erro) {
      debugPrint('Erro ao alterar o nome: $erro');
      _mensagem('Não foi possível alterar o nome. Verifique sua internet e tente de novo.');
    }
  }

  Future<void> _sair() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Sair da conta?'),
        content: const Text('Você vai precisar entrar de novo com e-mail e senha.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contexto, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(contexto, true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    // Mesmo caminho do Sair do menu lateral (o main.dart também volta ao
    // Login ao receber signedOut).
    final navegador = Navigator.of(context);
    try {
      await _supabase.auth.signOut();
    } catch (erro, pilha) {
      debugPrint('Erro ao sair: $erro\n$pilha');
    }
    navegador.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const Login()),
      (rota) => false,
    );
  }

  void _mensagem(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  // ---------------------------------------------------------------------------
  // Interface
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final email = _usuario?.email ?? '—';
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações'), elevation: 0),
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
                  _cabecalho(context, email),
                  const SizedBox(height: 24),
                  _secao(context, 'Perfil', [
                    _opcao(
                      context,
                      icone: Icons.photo_camera_outlined,
                      titulo: 'Foto de perfil',
                      subtitulo: _enviandoFoto ? 'Enviando…' : 'Escolher uma imagem da galeria',
                      aoTocar: _enviandoFoto ? null : _trocarFoto,
                    ),
                    _opcao(
                      context,
                      icone: Icons.badge_outlined,
                      titulo: 'Nome',
                      subtitulo: _carregando ? 'Carregando…' : _nomeExibido,
                      aoTocar: _carregando ? null : _trocarNome,
                    ),
                  ]),
                  const SizedBox(height: 16),
                  _secao(context, 'Conta', [
                    _opcao(
                      context,
                      icone: Icons.alternate_email,
                      titulo: 'E-mail',
                      subtitulo: email,
                    ),
                    _opcao(
                      context,
                      icone: Icons.logout,
                      titulo: 'Sair da conta',
                      perigo: true,
                      aoTocar: _sair,
                    ),
                  ]),
                  const SizedBox(height: 16),
                  _secao(context, 'Aplicativo', [
                    _opcao(
                      context,
                      icone: Icons.info_outline,
                      titulo: 'Sobre o MicroLearning App',
                      subtitulo: 'Equipe, instituição e código',
                      aoTocar: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const Sobre()),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Faixa no topo (mesmo degradê da tela Sobre) com foto, nome, e-mail e papel.
  Widget _cabecalho(BuildContext context, String email) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final foto = _fotoLocal != null
        ? MemoryImage(_fotoLocal!)
        : (_avatarUrl != null ? NetworkImage(_avatarUrl!) : null) as ImageProvider?;

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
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
          Semantics(
            button: true,
            label: 'Trocar foto de perfil',
            child: GestureDetector(
              onTap: _enviandoFoto ? null : _trocarFoto,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: cores.onPrimary, shape: BoxShape.circle),
                    child: CircleAvatar(
                      radius: 46,
                      backgroundColor: cores.primaryContainer,
                      foregroundColor: cores.onPrimaryContainer,
                      backgroundImage: foto,
                      child: foto == null
                          ? Text(_iniciais,
                              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700))
                          : null,
                    ),
                  ),
                  if (_enviandoFoto)
                    const SizedBox(
                      width: 100,
                      height: 100,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: cores.secondaryContainer,
                        shape: BoxShape.circle,
                        border: Border.all(color: cores.onPrimary, width: 2),
                      ),
                      child: Icon(Icons.photo_camera,
                          size: 18, color: cores.onSecondaryContainer),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            _carregando ? ' ' : _nomeExibido,
            textAlign: TextAlign.center,
            style: tema.textTheme.titleLarge?.copyWith(
              color: cores.onPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            email,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: tema.textTheme.bodyMedium?.copyWith(
              color: cores.onPrimary.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: 12),
          // Enquanto carrega, não mostra papel (evita "Aluno" por um instante).
          if (!_carregando)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: cores.onPrimary.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_iconePapel, size: 16, color: cores.onPrimary),
                  const SizedBox(width: 6),
                  Text(
                    _rotuloPapel,
                    style: tema.textTheme.labelLarge?.copyWith(color: cores.onPrimary),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _secao(BuildContext context, String titulo, List<Widget> opcoes) {
    final tema = Theme.of(context);
    return Container(
      decoration: AppTema.cartao(context),
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              titulo,
              style: tema.textTheme.titleMedium?.copyWith(
                color: tema.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6),
          ...opcoes,
        ],
      ),
    );
  }

  Widget _opcao(
    BuildContext context, {
    required IconData icone,
    required String titulo,
    String? subtitulo,
    VoidCallback? aoTocar,
    bool perigo = false,
  }) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final corTexto = perigo ? cores.error : cores.onSurface;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: perigo ? cores.errorContainer : cores.primaryContainer,
          shape: BoxShape.circle,
        ),
        child: Icon(icone,
            size: 22, color: perigo ? cores.onErrorContainer : cores.onPrimaryContainer),
      ),
      title: Text(titulo,
          style: tema.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: corTexto,
          )),
      subtitle: subtitulo == null
          ? null
          : Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: aoTocar == null ? null : Icon(Icons.chevron_right, color: cores.onSurfaceVariant),
      onTap: aoTocar,
    );
  }
}

/// Diálogo para o novo nome (1 a 120 caracteres, como a check de `perfis.nome`).
/// O controller vive no State do diálogo (lição: não descartá-lo antes de o
/// diálogo terminar de fechar).
class _DialogoNome extends StatefulWidget {
  const _DialogoNome({required this.atual});

  final String atual;

  @override
  State<_DialogoNome> createState() => _DialogoNomeState();
}

class _DialogoNomeState extends State<_DialogoNome> {
  late final _texto = TextEditingController(text: widget.atual);

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valido = _texto.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Alterar nome'),
      content: TextField(
        controller: _texto,
        autofocus: true,
        maxLength: 120,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Nome'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (valido) Navigator.pop(context, _texto.text.trim());
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: valido ? () => Navigator.pop(context, _texto.text.trim()) : null,
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
