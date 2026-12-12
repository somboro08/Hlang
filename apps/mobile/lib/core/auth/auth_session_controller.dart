import 'package:flutter/foundation.dart';

import 'auth_token_store.dart';
import 'profile_api.dart';
import 'supabase_auth_api.dart';

enum AuthSessionStatus {
  signedOut,
  signedIn,
  emailConfirmationRequired,
}

class AuthSessionController extends ChangeNotifier {
  AuthSessionController({
    required SupabaseAuthApi authApi,
    required AuthProfileApi profileApi,
    required AuthTokenStore tokenStore,
  })  : _authApi = authApi,
        _profileApi = profileApi,
        _tokenStore = tokenStore;

  final SupabaseAuthApi _authApi;
  final AuthProfileApi _profileApi;
  final AuthTokenStore _tokenStore;

  AuthSessionStatus _status = AuthSessionStatus.signedOut;
  AuthenticatedUserProfile? _profile;
  bool _busy = false;
  String? _message;
  bool _disposed = false;

  AuthSessionStatus get status => _status;
  AuthenticatedUserProfile? get profile => _profile;
  bool get isBusy => _busy;
  String? get message => _message;
  bool get isSignedIn => _status == AuthSessionStatus.signedIn;

  /// Returns a refreshed Supabase access token for authenticated Go API calls.
  Future<String> requireAccessToken() => _authApi.requireAccessToken();

  Future<void> restore() async {
    AuthCredentials? credentials;
    try {
      credentials = await _tokenStore.read();
    } on Exception {
      _setSignedOut(message: 'Le stockage sécurisé est indisponible sur cet appareil.');
      _notifyListeners();
      return;
    }
    if (credentials == null) {
      _setSignedOut();
      return;
    }

    _busy = true;
    _message = null;
    _notifyListeners();
    try {
      // Refresh if needed before asking the Go API for the profile.
      await _authApi.requireAccessToken();
      _status = AuthSessionStatus.signedIn;
      await _loadProfile();
    } on SupabaseAuthException catch (error) {
      if (error.statusCode == 400 || error.statusCode == 401 || error.statusCode == 403) {
        _setSignedOut(message: error.message);
      } else {
        // Keep the local session when refresh fails because the device is offline.
        _status = AuthSessionStatus.signedIn;
        _message = error.message;
      }
    } on AuthProfileApiException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        _setSignedOut(message: error.message);
      } else {
        // The token can be valid even while the Go API is temporarily offline.
        _status = AuthSessionStatus.signedIn;
        _message = error.message;
      }
    } on Exception {
      // A storage, transport or decoding failure must not crash app startup.
      // Preserve the local session and allow the user to retry profile loading.
      _status = AuthSessionStatus.signedIn;
      _profile = null;
      _message = 'Le profil est momentanément indisponible. Réessaie plus tard.';
    } finally {
      _busy = false;
      _notifyListeners();
    }
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    await _run(() async {
      await _authApi.signInWithPassword(email: email, password: password);
      _status = AuthSessionStatus.signedIn;
      await _loadProfile();
    });
  }

  Future<SignUpResult?> signUp({
    required String email,
    required String password,
  }) async {
    SignUpResult? result;
    await _run(() async {
      result = await _authApi.signUpWithPassword(
        email: email,
        password: password,
      );
      if (result!.sessionCreated) {
        _status = AuthSessionStatus.signedIn;
        await _loadProfile();
      } else {
        _status = AuthSessionStatus.emailConfirmationRequired;
        _profile = null;
        _message = 'Vérifie ta boîte e-mail pour confirmer ton compte.';
      }
    });
    return result;
  }

  Future<bool> requestPasswordReset({required String email}) async {
    _busy = true;
    _message = null;
    _notifyListeners();
    try {
      await _authApi.requestPasswordReset(email: email);
      _message = 'Si un compte correspond à cette adresse, un code de réinitialisation sera envoyé.';
      return true;
    } on SupabaseAuthException catch (error) {
      _message = error.message;
      return false;
    } on Exception {
      _message = 'Impossible de demander la réinitialisation pour le moment.';
      return false;
    } finally {
      _busy = false;
      _notifyListeners();
    }
  }

  Future<bool> completePasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    _busy = true;
    _message = null;
    _notifyListeners();
    try {
      await _authApi.resetPasswordWithOtp(
        email: email,
        token: code,
        newPassword: newPassword,
      );
      _status = AuthSessionStatus.signedIn;
      await _loadProfile();
      _message ??= 'Ton mot de passe a été modifié.';
      return true;
    } on SupabaseAuthException catch (error) {
      _message = error.message;
      return false;
    } on Exception {
      _message = 'Impossible de modifier le mot de passe. Vérifie le code et réessaie.';
      return false;
    } finally {
      _busy = false;
      _notifyListeners();
    }
  }

  Future<bool> reauthenticateWithPassword({required String password}) async {
    _busy = true;
    _message = null;
    _notifyListeners();
    try {
      await _authApi.reauthenticateWithPassword(password: password);
      return true;
    } on SupabaseAuthException catch (error) {
      _message = error.message;
      return false;
    } on Exception {
      _message = 'La vérification du mot de passe a échoué.';
      return false;
    } finally {
      _busy = false;
      _notifyListeners();
    }
  }

  Future<void> updateProfile({
    required String displayName,
    required String bio,
    required String preferredLocale,
  }) async {
    await _run(() async {
      _profile = await _profileApi.updateProfile(
        displayName: displayName,
        bio: bio,
        preferredLocale: preferredLocale,
      );
    });
  }

  Future<void> signOut() async {
    _busy = true;
    _message = null;
    _notifyListeners();
    try {
      await _authApi.signOut();
    } finally {
      // Enforce local credential removal at the session boundary as well as
      // in the Auth client. This also covers failures while reading tokens.
      String? cleanupMessage;
      try {
        await _tokenStore.clear();
      } on Exception {
        cleanupMessage = 'La session locale n’a pas pu être supprimée du stockage sécurisé.';
      }
      _setSignedOut(message: cleanupMessage);
      _busy = false;
      _notifyListeners();
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    _busy = true;
    _message = null;
    _notifyListeners();
    try {
      await action();
    } on SupabaseAuthException catch (error) {
      _message = error.message;
    } on AuthProfileApiException catch (error) {
      // Keep the authenticated session if profile loading fails transiently.
      _status = AuthSessionStatus.signedIn;
      _message = error.message;
    } on Exception {
      _message = 'Une erreur inattendue est survenue.';
    } finally {
      _busy = false;
      _notifyListeners();
    }
  }

  Future<void> _loadProfile() async {
    try {
      _profile = await _profileApi.currentProfile();
      _message = null;
    } on AuthProfileApiException catch (error) {
      _profile = null;
      if (error.statusCode == 401 || error.statusCode == 403) {
        _setSignedOut(message: error.message);
      } else {
        _message = error.message;
      }
    }
  }

  void _setSignedOut({String? message}) {
    _status = AuthSessionStatus.signedOut;
    _profile = null;
    _message = message;
  }

  void _notifyListeners() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authApi.close();
    _profileApi.close();
    super.dispose();
  }
}
