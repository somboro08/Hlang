import 'package:flutter/material.dart';

import '../../core/auth/auth_session_controller.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({required this.authSession, super.key});

  final AuthSessionController authSession;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _displayNameController = TextEditingController();
  final _bioController = TextEditingController();
  final _localeController = TextEditingController(text: 'fr');
  String? _loadedProfileId;
  bool _isSignUp = false;
  bool _obscurePassword = true;

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (_isSignUp) {
      await widget.authSession.signUp(email: email, password: password);
    } else {
      await widget.authSession.signIn(email: email, password: password);
    }
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.authSession.updateProfile(
      displayName: _displayNameController.text,
      bio: _bioController.text,
      preferredLocale: _localeController.text,
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _displayNameController.dispose();
    _bioController.dispose();
    _localeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: AnimatedBuilder(
        animation: widget.authSession,
        builder: (context, _) {
          final auth = widget.authSession;
          if (auth.isSignedIn) {
            final profile = auth.profile;
            if (profile != null && _loadedProfileId != profile.id) {
              _loadedProfileId = profile.id;
              _displayNameController.text = profile.displayName;
              _bioController.text = profile.bio ?? '';
              _localeController.text = profile.preferredLocale;
            }
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 24),
                const CircleAvatar(
                  radius: 38,
                  child: Icon(Icons.person_outline, size: 38),
                ),
                const SizedBox(height: 18),
                Text(
                  profile?.displayName.isNotEmpty == true
                      ? profile!.displayName
                      : 'Compte Hlang connecté',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                if (profile != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    profile.preferredLocale,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                if (auth.message != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    auth.message!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                if (profile != null) ...[
                  const SizedBox(height: 24),
                  Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _displayNameController,
                          maxLength: 80,
                          decoration: const InputDecoration(labelText: 'Nom affiché'),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty || text.length > 80) return 'Saisis un nom de 1 à 80 caractères.';
                            return null;
                          },
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _bioController,
                          maxLength: 500,
                          maxLines: 3,
                          decoration: const InputDecoration(labelText: 'À propos de moi'),
                          validator: (value) => (value?.length ?? 0) > 500 ? '500 caractères maximum.' : null,
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _localeController,
                          maxLength: 24,
                          decoration: const InputDecoration(labelText: 'Langue de l’application', hintText: 'fr ou fr-bj'),
                          validator: (value) {
                            final locale = value?.trim() ?? '';
                            return RegExp(r'^[a-z]{2,3}(-[a-z0-9]{2,8})?
                OutlinedButton.icon(
                  onPressed: auth.isBusy ? null : widget.authSession.signOut,
                  icon: const Icon(Icons.logout),
                  label: const Text('Se déconnecter'),
                ),
              ],
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
            children: [
              const Icon(Icons.language, size: 48),
              const SizedBox(height: 20),
              Text(
                auth.status == AuthSessionStatus.emailConfirmationRequired
                    ? 'Confirme ton adresse e-mail'
                    : _isSignUp
                        ? 'Créer un compte Hlang'
                        : 'Bienvenue sur Hlang',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                auth.status == AuthSessionStatus.emailConfirmationRequired
                    ? auth.message ?? 'Un lien de confirmation a été envoyé.'
                    : 'Connecte-toi pour participer à la construction du corpus linguistique.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              if (auth.status == AuthSessionStatus.emailConfirmationRequired) ...[
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      _isSignUp = false;
                      _passwordController.clear();
                    });
                  },
                  child: const Text('Retour à la connexion'),
                ),
              ] else ...[
                const SizedBox(height: 28),
                Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'Adresse e-mail',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          if (!email.contains('@') ||
                              email.startsWith('@') ||
                              email.endsWith('@')) {
                            return 'Saisis une adresse e-mail valide.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        autofillHints: _isSignUp
                            ? const [AutofillHints.newPassword]
                            : const [AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: 'Mot de passe',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if ((value ?? '').length < 8) {
                            return '8 caractères minimum.';
                          }
                          return null;
                        },
                      ),
                      if (auth.message != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          auth.message!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ],
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: auth.isBusy ? null : _submit,
                          child: auth.isBusy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(_isSignUp ? 'Créer mon compte' : 'Se connecter'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: auth.isBusy
                      ? null
                      : () => setState(() {
                            _isSignUp = !_isSignUp;
                            _passwordController.clear();
                          }),
                  child: Text(
                    _isSignUp
                        ? 'J’ai déjà un compte'
                        : 'Je n’ai pas encore de compte',
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
).hasMatch(locale)
                                ? null
                                : 'Format attendu : fr ou fr-bj.';
                          },
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: auth.isBusy ? null : _saveProfile,
                            child: const Text('Enregistrer mon profil'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 28),
                OutlinedButton.icon(
                  onPressed: auth.isBusy ? null : widget.authSession.signOut,
                  icon: const Icon(Icons.logout),
                  label: const Text('Se déconnecter'),
                ),
              ],
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
            children: [
              const Icon(Icons.language, size: 48),
              const SizedBox(height: 20),
              Text(
                auth.status == AuthSessionStatus.emailConfirmationRequired
                    ? 'Confirme ton adresse e-mail'
                    : _isSignUp
                        ? 'Créer un compte Hlang'
                        : 'Bienvenue sur Hlang',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                auth.status == AuthSessionStatus.emailConfirmationRequired
                    ? auth.message ?? 'Un lien de confirmation a été envoyé.'
                    : 'Connecte-toi pour participer à la construction du corpus linguistique.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              if (auth.status == AuthSessionStatus.emailConfirmationRequired) ...[
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      _isSignUp = false;
                      _passwordController.clear();
                    });
                  },
                  child: const Text('Retour à la connexion'),
                ),
              ] else ...[
                const SizedBox(height: 28),
                Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'Adresse e-mail',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          if (!email.contains('@') ||
                              email.startsWith('@') ||
                              email.endsWith('@')) {
                            return 'Saisis une adresse e-mail valide.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        autofillHints: _isSignUp
                            ? const [AutofillHints.newPassword]
                            : const [AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: 'Mot de passe',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if ((value ?? '').length < 8) {
                            return '8 caractères minimum.';
                          }
                          return null;
                        },
                      ),
                      if (auth.message != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          auth.message!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ],
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: auth.isBusy ? null : _submit,
                          child: auth.isBusy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(_isSignUp ? 'Créer mon compte' : 'Se connecter'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: auth.isBusy
                      ? null
                      : () => setState(() {
                            _isSignUp = !_isSignUp;
                            _passwordController.clear();
                          }),
                  child: Text(
                    _isSignUp
                        ? 'J’ai déjà un compte'
                        : 'Je n’ai pas encore de compte',
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
