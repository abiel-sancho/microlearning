import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:testeapp/inicio.dart';
import 'package:testeapp/verificar_codigo.dart';

/// Tela de login, cadastro e recuperação de senha.
///
/// Antes usava o componente pronto `SupaEmailAuth` (pacote supabase_auth_ui),
/// que não permite mostrar/ocultar a senha nem controlar as mensagens.
/// Agora o formulário é próprio, com o mesmo layout, e chama o Supabase direto.
class Login extends StatefulWidget {
  const Login({super.key});

  @override
  State<Login> createState() => _LoginState();
}

/// Os três modos que a tela pode mostrar.
enum _Modo { entrar, criarConta, recuperarSenha }

class _LoginState extends State<Login> {
  /// Espaço entre o formulário e as bordas da tela.
  static const double _margem = 24;

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _senhaController = TextEditingController();
  final _confirmarSenhaController = TextEditingController();
  final _nomeController = TextEditingController();

  _Modo _modo = _Modo.entrar;
  bool _carregando = false;

  // Cada campo de senha tem o seu próprio "olho".
  bool _ocultarSenha = true;
  bool _ocultarConfirmacao = true;

  SupabaseClient get _supabase => Supabase.instance.client;

  @override
  void dispose() {
    _emailController.dispose();
    _senhaController.dispose();
    _confirmarSenhaController.dispose();
    _nomeController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Ações
  // ---------------------------------------------------------------------------

  Future<void> _enviar() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _carregando = true);
    try {
      switch (_modo) {
        case _Modo.entrar:
          await _entrar();
        case _Modo.criarConta:
          await _criarConta();
        case _Modo.recuperarSenha:
          await _recuperarSenha();
      }
    } catch (erro) {
      _mostrarMensagem(_traduzirErro(erro), erro: true);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _entrar() async {
    await _supabase.auth.signInWithPassword(
      email: _emailController.text.trim(),
      password: _senhaController.text,
    );
    _irParaInicio();
  }

  Future<void> _criarConta() async {
    final resposta = await _supabase.auth.signUp(
      email: _emailController.text.trim(),
      password: _senhaController.text,
      data: {'username': _nomeController.text.trim()},
    );

    // Quando a confirmação de e-mail está ligada e o e-mail já tem conta,
    // o Supabase não dá erro: devolve um usuário sem identidades.
    if (resposta.user?.identities?.isEmpty ?? false) {
      _mostrarMensagem(
        'Este email já está cadastrado. Faça login.',
        erro: true,
      );
      _trocarModo(_Modo.entrar);
      return;
    }

    if (resposta.session != null) {
      // Confirmação de e-mail desligada: a pessoa já entra direto.
      _mostrarMensagem('Conta criada com sucesso!');
      _irParaInicio();
    } else {
      // Confirmação de e-mail ligada: a pessoa digita o código que chegou por
      // email. Se voltar desta tela, cai no login.
      _trocarModo(_Modo.entrar);
      _abrirCodigo(TipoCodigo.cadastro);
    }
  }

  Future<void> _recuperarSenha() async {
    await _supabase.auth.resetPasswordForEmail(_emailController.text.trim());
    _trocarModo(_Modo.entrar);
    _abrirCodigo(TipoCodigo.recuperacao);
  }

  /// Abre a tela onde se digita o código de 6 dígitos enviado por email.
  void _abrirCodigo(TipoCodigo tipo) {
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            VerificarCodigo(email: _emailController.text.trim(), tipo: tipo),
      ),
    );
  }

  /// Troca a tela de login pela tela inicial. Com `pushReplacement`, o botão
  /// "voltar" não traz a pessoa de volta ao login depois de entrar.
  void _irParaInicio() {
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => InicioScreen()),
    );
  }

  void _trocarModo(_Modo novo) {
    if (!mounted) return;
    setState(() {
      _modo = novo;
      _ocultarSenha = true;
      _ocultarConfirmacao = true;
    });
  }

  // ---------------------------------------------------------------------------
  // Mensagens
  // ---------------------------------------------------------------------------

  /// Mostra a mensagem no rodapé. Antes o SnackBar era criado mas nunca
  /// exibido, porque faltava o `showSnackBar`.
  void _mostrarMensagem(String texto, {bool erro = false}) {
    if (!mounted) return;
    final cores = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            texto,
            textAlign: TextAlign.center,
            style: erro ? TextStyle(color: cores.onError) : null,
          ),
          backgroundColor: erro ? cores.error : null,
          duration: const Duration(seconds: 5),
          width: 280,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 20),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
  }

  /// Converte os erros do Supabase (em inglês) em mensagens em português.
  /// Lista de códigos: documentação do Supabase Auth, "Error codes".
  String _traduzirErro(Object erro) {
    if (erro is AuthRetryableFetchException) {
      return 'Sem conexão com o servidor. Verifique sua internet e tente novamente.';
    }
    if (erro is AuthException) {
      switch (erro.code) {
        case 'invalid_credentials':
          return 'Email ou senha incorretos.';
        case 'email_not_confirmed':
          return 'Confirme seu email antes de entrar. Verifique sua caixa de entrada.';
        case 'user_already_exists':
        case 'email_exists':
          return 'Este email já está cadastrado. Faça login.';
        case 'weak_password':
          return 'Senha fraca. Escolha uma senha mais forte.';
        case 'over_email_send_rate_limit':
        case 'over_request_rate_limit':
          return 'Muitas tentativas. Aguarde alguns minutos e tente de novo.';
        case 'email_address_invalid':
          return 'Digite um email válido.';
        case 'signup_disabled':
          return 'O cadastro de novas contas está desativado no momento.';
      }
    }
    return 'Um erro inesperado aconteceu. Tente novamente.';
  }

  // ---------------------------------------------------------------------------
  // Validações
  // ---------------------------------------------------------------------------

  static final _formatoEmail = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  String? _validarEmail(String? valor) {
    if (valor == null || !_formatoEmail.hasMatch(valor.trim())) {
      return 'Digite um email válido';
    }
    return null;
  }

  String? _validarSenha(String? valor) {
    if (valor == null || valor.length < 6) {
      return 'Digite uma senha que tenha no mínimo 6 caracteres';
    }
    return null;
  }

  String? _validarConfirmacao(String? valor) {
    if (valor != _senhaController.text) return 'As senhas não são iguais';
    return null;
  }

  String? _validarNome(String? valor) {
    if (valor == null || valor.trim().isEmpty) {
      return 'Esse campo deve ser preenchido';
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Interface
  // ---------------------------------------------------------------------------

  /// Ícone de olho que alterna entre mostrar e ocultar a senha.
  Widget _botaoVisibilidade({
    required bool oculto,
    required VoidCallback aoTocar,
  }) {
    return IconButton(
      icon: Icon(oculto ? Icons.visibility_off : Icons.visibility),
      tooltip: oculto ? 'Mostrar senha' : 'Ocultar senha',
      onPressed: aoTocar,
    );
  }

  /// Decoração comum dos campos: sem borda e com sombra, só nesta tela. A linha
  /// aparece no campo tocado e no campo com erro. O aviso de erro tem até duas
  /// linhas, para não ficar cortado.
  InputDecoration _decoracao({
    required IconData icone,
    required String rotulo,
    Widget? sufixo,
  }) {
    final cores = Theme.of(context).colorScheme;
    _BordaComSombra borda(BorderSide linha) => _BordaComSombra(
      borderSide: linha,
      corDaSombra: cores.shadow.withValues(alpha: 0.18),
    );
    final semLinha = borda(BorderSide.none);
    final linhaDeErro = borda(BorderSide(color: cores.error, width: 1.5));

    return InputDecoration(
      prefixIcon: Icon(icone),
      label: Text(rotulo),
      suffixIcon: sufixo,
      // O rótulo sobe para dentro do campo, por isso a margem vertical é menor.
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      errorMaxLines: 2,
      border: semLinha,
      enabledBorder: semLinha,
      focusedBorder: borda(BorderSide(color: cores.primary, width: 1.5)),
      errorBorder: linhaDeErro,
      focusedErrorBorder: linhaDeErro,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final entrando = _modo == _Modo.entrar;
    final criando = _modo == _Modo.criarConta;
    final recuperando = _modo == _Modo.recuperarSenha;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          // Rola quando o teclado abre, em vez de estourar a tela. A altura
          // mínima (a da tela, menos as margens) centraliza o formulário.
          builder: (context, limites) => SingleChildScrollView(
            padding: const EdgeInsets.all(_margem),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0, limites.maxHeight - 2 * _margem),
              ),
              child: Center(
                // Em tablet e na web o formulário não estica além de 400 px.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: AutofillGroup(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(28),
                              child: Image.asset(
                                'assets/icon/logoapp.png',
                                width: 120,
                                height: 120,
                                semanticLabel: 'Logo do MicroLearning App',
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'MicroLearning App',
                            textAlign: TextAlign.center,
                            style: textos.headlineSmall?.copyWith(
                              color: cores.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            switch (_modo) {
                              _Modo.entrar => 'Entre na sua conta',
                              _Modo.criarConta => 'Crie sua conta',
                              _Modo.recuperarSenha => 'Recupere sua senha',
                            },
                            textAlign: TextAlign.center,
                            style: textos.bodyLarge?.copyWith(
                              color: cores.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 24),

                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            autovalidateMode: AutovalidateMode.onUserInteraction,
                            textInputAction: recuperando
                                ? TextInputAction.done
                                : TextInputAction.next,
                            validator: _validarEmail,
                            onFieldSubmitted: (_) {
                              if (recuperando) _enviar();
                            },
                            decoration: _decoracao(
                              icone: Icons.email,
                              rotulo: 'Digite seu email:',
                            ),
                          ),

                          if (!recuperando) ...[
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _senhaController,
                              obscureText: _ocultarSenha,
                              autofillHints: entrando
                                  ? const [AutofillHints.password]
                                  : const [AutofillHints.newPassword],
                              autovalidateMode: AutovalidateMode.onUserInteraction,
                              textInputAction: entrando
                                  ? TextInputAction.done
                                  : TextInputAction.next,
                              validator: _validarSenha,
                              onFieldSubmitted: (_) {
                                if (entrando) _enviar();
                              },
                              decoration: _decoracao(
                                icone: Icons.lock,
                                rotulo: 'Senha:',
                                sufixo: _botaoVisibilidade(
                                  oculto: _ocultarSenha,
                                  aoTocar: () =>
                                      setState(() => _ocultarSenha = !_ocultarSenha),
                                ),
                              ),
                            ),
                          ],

                          if (entrando)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _carregando
                                    ? null
                                    : () => _trocarModo(_Modo.recuperarSenha),
                                child: const Text('Esqueceu a senha?'),
                              ),
                            ),

                          if (criando) ...[
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _confirmarSenhaController,
                              obscureText: _ocultarConfirmacao,
                              autovalidateMode: AutovalidateMode.onUserInteraction,
                              textInputAction: TextInputAction.next,
                              validator: _validarConfirmacao,
                              decoration: _decoracao(
                                icone: Icons.lock,
                                rotulo: 'Confirme a senha',
                                sufixo: _botaoVisibilidade(
                                  oculto: _ocultarConfirmacao,
                                  aoTocar: () => setState(
                                    () => _ocultarConfirmacao = !_ocultarConfirmacao,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _nomeController,
                              autofillHints: const [AutofillHints.name],
                              textCapitalization: TextCapitalization.words,
                              autovalidateMode: AutovalidateMode.onUserInteraction,
                              textInputAction: TextInputAction.done,
                              validator: _validarNome,
                              onFieldSubmitted: (_) => _enviar(),
                              decoration: _decoracao(
                                icone: Icons.person,
                                rotulo: 'Nome',
                              ),
                            ),
                          ],

                          SizedBox(height: entrando ? 8 : 16),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(0, 52),
                            ),
                            // Desligado enquanto espera o Supabase: evita clique duplo.
                            onPressed: _carregando ? null : _enviar,
                            child: _carregando
                                ? SizedBox(
                                    height: 16,
                                    width: 16,
                                    child: CircularProgressIndicator(
                                      color: cores.primary,
                                      strokeWidth: 1.5,
                                    ),
                                  )
                                : Text(switch (_modo) {
                                    _Modo.entrar => 'Entrar',
                                    _Modo.criarConta => 'Criar conta',
                                    _Modo.recuperarSenha =>
                                      'Enviar email de redefinição de senha',
                                  }),
                          ),
                          const SizedBox(height: 16),

                          if (recuperando)
                            TextButton(
                              onPressed: _carregando
                                  ? null
                                  : () => _trocarModo(_Modo.entrar),
                              child: const Text('Voltar para Login'),
                            )
                          else
                            TextButton(
                              // Desligado durante a espera, como o botão principal.
                              onPressed: _carregando
                                  ? null
                                  : () => _trocarModo(
                                      entrando ? _Modo.criarConta : _Modo.entrar,
                                    ),
                              child: Text(
                                entrando
                                    ? 'Não tem uma conta? Criar'
                                    : 'Já tem uma conta? Entrar',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Borda dos campos do login: desenha uma sombra em volta da caixa e, se houver,
/// a linha (campo tocado ou com erro).
///
/// A sombra fica na borda, e não num `Card` em volta do campo, porque assim ela
/// não cresce quando o aviso de erro aparece embaixo.
class _BordaComSombra extends OutlineInputBorder {
  const _BordaComSombra({
    required this.corDaSombra,
    super.borderSide = BorderSide.none,
    super.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });

  final Color corDaSombra;

  /// `false` faz o rótulo subir para dentro do campo, e não para cima da borda.
  @override
  bool get isOutline => false;

  @override
  _BordaComSombra copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) {
    return _BordaComSombra(
      corDaSombra: corDaSombra,
      borderSide: borderSide ?? this.borderSide,
      borderRadius: borderRadius ?? this.borderRadius,
    );
  }

  // Sem estes dois, a sombra sumiria durante a animação de troca de borda.
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is _BordaComSombra
      ? copyWith(borderSide: BorderSide.lerp(a.borderSide, borderSide, t))
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is _BordaComSombra
      ? copyWith(borderSide: BorderSide.lerp(borderSide, b.borderSide, t))
      : super.lerpTo(b, t);

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {
    final caixa = borderRadius.toRRect(rect);
    final sombra = BoxShadow(
      color: corDaSombra,
      blurRadius: 14,
      offset: const Offset(0, 5),
    );

    // A borda é pintada por cima do fundo: o recorte deixa a sombra só do lado
    // de fora da caixa.
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(40))
        ..addRRect(caixa),
    );
    canvas.drawRRect(caixa.shift(sombra.offset), sombra.toPaint());
    canvas.restore();

    if (borderSide != BorderSide.none) {
      super.paint(canvas, rect, textDirection: textDirection);
    }
  }

  @override
  bool operator ==(Object other) =>
      super == other &&
      other is _BordaComSombra &&
      other.corDaSombra == corDaSombra;

  @override
  int get hashCode => Object.hash(super.hashCode, corDaSombra);
}