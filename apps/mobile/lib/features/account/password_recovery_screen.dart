import 'package:flutter/material.dart';

import '../../core/auth/auth_session_controller.dart';

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({
    required this.authSession,
    required this.initialEmail,
    super.key,
  });

  final AuthSessionController authSession;
  final String initialEmail;

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();
  bool _codeSent = false;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final sent = await widget.authSession.requestPasswordReset(
      email: _emailController.text.trim(),
    );
    if (sent && mounted) {
      setState(() => _codeSent = true);
    }
  }

  Future<void> _completeReset() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final completed = await widget.authSession.completePasswordReset(
      email: _emailController.text.trim(),
      code: _codeController.text.trim(),
      newPassword: _passwordController.text,
    );
    if (completed && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mot de passe modifié avec succès.')),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Récupérer mon compte')),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: widget.authSession,
          builder: (context, _) {
            final busy = widget.authSession.isBusy;
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 20),
                const Icon(Icons.lock_reset, size: 48),
                const SizedBox(height: 18),
                Text(
                  _codeSent ? 'Vérifier le code reçu' : 'Mot de passe oublié ?',
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  _codeSent
                      ? 'Saisis le code envoyé par e-mail, puis choisis un nouveau mot de passe.'
                      : 'Nous t’enverrons un code à usage unique à l’adresse associée à ton compte.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _emailController,
                        readOnly: _codeSent,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Adresse e-mail',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          final at = email.indexOf('@');
                          final valid = at > 0 &&
                              at == email.lastIndexOf('@') &&
                              at < email.length - 3 &&
                              email.indexOf('.', at) > at + 1 &&
                              !email.contains(' ');
                          return valid ? null : 'Saisis une adresse e-mail valide.';
                        },
                      ),
                      if (_codeSent) ...[
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _codeController,
                          keyboardType: TextInputType.number,
                          maxLength: 12,
                          decoration: const InputDecoration(
                            labelText: 'Code reçu par e-mail',
                            prefixIcon: Icon(Icons.pin_outlined),
                          ),
                          validator: (value) =>
                              RegExp(r'^[0-9]{6,12}$').hasMatch(value?.trim() ?? '')
                                  ? null
                                  : 'Saisis le code numérique reçu.',
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          autofillHints: const [AutofillHints.newPassword],
                          decoration: InputDecoration(
                            labelText: 'Nouveau mot de passe',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                              icon: Icon(_obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined),
                            ),
                          ),
                          validator: (value) {
                            final password = value ?? '';
                            return password.length >= 8 && password.length <= 128
                                ? null
                                : 'Utilise entre 8 et 128 caractères.';
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _confirmationController,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Confirmer le mot de passe',
                            prefixIcon: Icon(Icons.lock_outline),
                          ),
                          validator: (value) => value == _passwordController.text
                              ? null
                              : 'Les deux mots de passe ne correspondent pas.',
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.authSession.message != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    widget.authSession.message!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: busy ? null : (_codeSent ? _completeReset : _sendCode),
                    child: busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_codeSent ? 'Modifier le mot de passe' : 'Envoyer le code'),
                  ),
                ),
                if (_codeSent) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: busy ? null : () => setState(() {
                      _codeSent = false;
                      _codeController.clear();
                      _passwordController.clear();
                      _confirmationController.clear();
                    }),
                    child: const Text('Utiliser une autre adresse e-mail'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
