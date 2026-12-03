import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:testeapp/inicio.dart';

/// Para que serve o código digitado na tela [VerificarCodigo].
enum TipoCodigo { cadastro, recuperacao }

/// Quantos dígitos tem o código do email. Precisa ser igual ao ajuste do
/// Supabase em Authentication > Providers > Email > "Email OTP Length"
/// (o padrão é 6).
const int _tamanhoCodigo = 6;

/// Segundos de espera antes de poder pedir outro código. O Supabase também
/// limita o reenvio (cerca de 1 por minuto).
const int _esperaReenvio = 60;

/// Mensagem em português para os erros do Supabase nas telas de código.
String _traduzirErro(Object erro) {
  if (erro is AuthRetryableFetchException) {
    return 'Sem conexão com o servidor. Verifique sua internet e tente novamente.';
  }
  if (erro is AuthException) {
    switch (erro.code) {
      case 'otp_expired':
        return 'Código inválido ou expirado. Peça um novo código.';
      case 'over_email_send_rate_limit':
      case 'over_request_rate_limit':
        return 'Muitas tentativas. Aguarde alguns minutos e tente de novo.';
      case 'same_password':
        return 'A nova senha precisa ser diferente da atual.';
      case 'weak_password':
        return 'Senha fraca. Escolha uma senha mais forte.';
    }
  }
  return 'Um erro inesperado aconteceu. Tente novamente.';
}

void _mostrarMensagem(BuildContext context, String texto) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(texto, textAlign: TextAlign.center)));
}

/// Tela onde a pessoa digita o código de 6 dígitos que chegou por email.
///
/// Serve para dois fluxos:
/// - [TipoCodigo.cadastro]: confirma o email da conta nova. Depois de
///   confirmar, a pessoa volta ao login com a conta pronta.
/// - [TipoCodigo.recuperacao]: "Esqueceu a senha?". O código cria uma sessão
///   temporária e a tela [NovaSenha] define a senha nova.
///
/// Não usa link nem deep link, então funciona igual no celular e na web.
class VerificarCodigo extends StatefulWidget {
  const VerificarCodigo({super.key, required this.email, required this.tipo});

  final String email;
  final TipoCodigo tipo;

  @override
  State<VerificarCodigo> createState() => _VerificarCodigoState();
}

class _VerificarCodigoState extends State<VerificarCodigo> {
  final _codigoController = TextEditingController();
  Timer? _timer;
  int _espera = _esperaReenvio;
  bool _carregando = false;
  String? _erro;

  SupabaseClient get _supabase => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _iniciarContagem();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codigoController.dispose();
    super.dispose();
  }

  void _iniciarContagem() {
    _timer?.cancel();
    _espera = _esperaReenvio;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _espera--);
      if (_espera <= 0) t.cancel();
    });
  }

  Future<void> _verificar() async {
    final codigo = _codigoController.text.trim();
    if (codigo.length != _tamanhoCodigo) {
      setState(() => _erro = 'Digite os $_tamanhoCodigo dígitos do código.');
      return;
    }
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final cadastro = widget.tipo == TipoCodigo.cadastro;
      await _supabase.auth.verifyOTP(
        type: cadastro ? OtpType.signup : OtpType.recovery,
        email: widget.email,
        token: codigo,
      );
      if (!mounted) return;
      if (cadastro) {
        // O código já cria a sessão. Como o pedido foi levar a pessoa ao
        // login depois de confirmar, saímos: o listener do main.dart leva
        // ao Login e limpa as telas. Para entrar direto no app, troque
        // estas duas linhas por um pushAndRemoveUntil para InicioScreen.
        _mostrarMensagem(context, 'Email confirmado! Faça login.');
        await _supabase.auth.signOut();
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const NovaSenha()),
        );
      }
    } catch (erro) {
      if (!mounted) return;
      // Código errado e código vencido voltam do Supabase como 'otp_expired'.
      setState(() => _erro = _traduzirErro(erro));
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _reenviar() async {
    setState(() => _erro = null);
    try {
      if (widget.tipo == TipoCodigo.cadastro) {
        await _supabase.auth.resend(type: OtpType.signup, email: widget.email);
      } else {
        await _supabase.auth.resetPasswordForEmail(widget.email);
      }
      if (!mounted) return;
      setState(_iniciarContagem);
      _mostrarMensagem(context, 'Enviamos um novo código.');
    } catch (erro) {
      if (mounted) setState(() => _erro = _traduzirErro(erro));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final cadastro = widget.tipo == TipoCodigo.cadastro;

    return Scaffold(
      appBar: AppBar(
        title: Text(cadastro ? 'Confirmar email' : 'Recuperar senha'),
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.mark_email_read, size: 64, color: cores.primary),
                  const SizedBox(height: 16),
                  Text(
                    'Digite o código enviado para',
                    textAlign: TextAlign.center,
                    style: textos.bodyLarge,
                  ),
                  Text(
                    widget.email,
                    textAlign: TextAlign.center,
                    style: textos.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cores.primary,
                    ),
                  ),
                  if (!cadastro) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Se esse email tiver conta, o código chega em instantes.',
                      textAlign: TextAlign.center,
                      style: textos.bodySmall?.copyWith(
                        color: cores.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  TextField(
                    controller: _codigoController,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    maxLength: _tamanhoCodigo,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: textos.headlineMedium?.copyWith(letterSpacing: 8),
                    onChanged: (_) {
                      if (_erro != null) setState(() => _erro = null);
                    },
                    onSubmitted: (_) => _verificar(),
                    decoration: InputDecoration(
                      counterText: '',
                      errorText: _erro,
                      errorMaxLines: 2,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                    ),
                    onPressed: _carregando ? null : _verificar,
                    child: _carregando
                        ? SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(
                              color: cores.primary,
                              strokeWidth: 1.5,
                            ),
                          )
                        : const Text('Confirmar'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _espera > 0 || _carregando ? null : _reenviar,
                    child: Text(
                      _espera > 0
                          ? 'Reenviar código em ${_espera}s'
                          : 'Reenviar código',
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
}

/// Define a senha nova depois de o código de recuperação ser aceito.
///
/// O código cria uma sessão temporária. Enquanto a senha não é salva, a tela
/// não pode ser fechada com o botão "voltar": só dá para salvar ou cancelar,
/// e cancelar encerra essa sessão (para ninguém ficar logado sem trocar a
/// senha).
class NovaSenha extends StatefulWidget {
  const NovaSenha({super.key});

  @override
  State<NovaSenha> createState() => _NovaSenhaState();
}

class _NovaSenhaState extends State<NovaSenha> {
  final _formKey = GlobalKey<FormState>();
  final _senhaController = TextEditingController();
  final _confirmarController = TextEditingController();
  bool _ocultar = true;
  bool _carregando = false;

  SupabaseClient get _supabase => Supabase.instance.client;

  @override
  void dispose() {
    _senhaController.dispose();
    _confirmarController.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _carregando = true);
    try {
      await _supabase.auth.updateUser(
        UserAttributes(password: _senhaController.text),
      );
      if (!mounted) return;
      _mostrarMensagem(context, 'Senha alterada com sucesso!');
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const InicioScreen()),
        (rota) => false,
      );
    } catch (erro) {
      if (mounted) _mostrarMensagem(context, _traduzirErro(erro));
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  /// Desiste da troca: encerra a sessão temporária. O listener do main.dart
  /// leva ao Login.
  Future<void> _cancelar() => _supabase.auth.signOut();

  String? _validarSenha(String? valor) {
    if (valor == null || valor.length < 6) {
      return 'Digite uma senha que tenha no mínimo 6 caracteres';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;

    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Nova senha'),
          automaticallyImplyLeading: false,
          elevation: 0,
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Código confirmado. Escolha a nova senha.',
                        textAlign: TextAlign.center,
                        style: textos.bodyLarge,
                      ),
                      const SizedBox(height: 24),
                      TextFormField(
                        controller: _senhaController,
                        obscureText: _ocultar,
                        autofillHints: const [AutofillHints.newPassword],
                        textInputAction: TextInputAction.next,
                        validator: _validarSenha,
                        decoration: InputDecoration(
                          labelText: 'Nova senha',
                          prefixIcon: const Icon(Icons.lock),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _ocultar
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            tooltip: _ocultar ? 'Mostrar senha' : 'Ocultar senha',
                            onPressed: () => setState(() => _ocultar = !_ocultar),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _confirmarController,
                        obscureText: _ocultar,
                        textInputAction: TextInputAction.done,
                        validator: (valor) => valor != _senhaController.text
                            ? 'As senhas não são iguais'
                            : null,
                        onFieldSubmitted: (_) => _salvar(),
                        decoration: const InputDecoration(
                          labelText: 'Confirme a senha',
                          prefixIcon: Icon(Icons.lock),
                        ),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                        ),
                        onPressed: _carregando ? null : _salvar,
                        child: const Text('Salvar nova senha'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _carregando ? null : _cancelar,
                        child: const Text('Cancelar'),
                      ),
                    ],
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