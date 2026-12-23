import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/services/supabase_errors.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/features/auth/models/auth_models.dart';

/// Authentification. Les widgets ne connaissent que cette interface.
abstract class AuthRepository {
  bool get isSimulated;

  AuthSession? get currentSession;

  /// Émet la session à chaque changement ; `null` quand elle se termine.
  Stream<AuthSession?> get sessionChanges;

  Future<AuthSession> signInWithEmail({
    required String email,
    required String password,
  });

  /// Envoie un code à 6 chiffres par SMS (connexion sans mot de passe).
  Future<void> requestLoginOtp(String phone);

  /// Valide le code SMS, pour une connexion ou pour confirmer une inscription.
  Future<AuthSession> verifyOtp({
    required String phone,
    required String code,
    required bool isSignUp,
  });

  Future<SignUpOutcome> signUp(SignUpData data);

  Future<void> signOut();
}

/// DÉMONSTRATION : comptes en mémoire, code SMS « 123456 ».
class DemoAuthRepository implements AuthRepository {
  DemoAuthRepository(this._backend);

  final DemoBackend _backend;

  @override
  bool get isSimulated => true;

  @override
  AuthSession? get currentSession => _backend.currentSession;

  @override
  Stream<AuthSession?> get sessionChanges => _backend.sessionChanges;

  @override
  Future<AuthSession> signInWithEmail({
    required String email,
    required String password,
  }) =>
      _backend.signInWithEmail(email, password);

  @override
  Future<void> requestLoginOtp(String phone) =>
      _backend.requestPhoneOtp(phone);

  @override
  Future<AuthSession> verifyOtp({
    required String phone,
    required String code,
    required bool isSignUp,
  }) =>
      _backend.verifyOtp(phone: phone, code: code, isSignUp: isSignUp);

  @override
  Future<SignUpOutcome> signUp(SignUpData data) => _backend.signUp(data);

  @override
  Future<void> signOut() => _backend.signOut();
}

/// Supabase Auth. Non vérifié contre un vrai projet : la configuration
/// (confirmation par e-mail, fournisseur SMS) change le comportement attendu.
/// La ligne `profiles` est supposée créée côté base à partir des métadonnées
/// d'inscription (trigger à confirmer avec le Membre 3).
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final sb.SupabaseClient _client;

  @override
  bool get isSimulated => false;

  AuthSession? _map(sb.Session? session) {
    final user = session?.user;
    if (session == null || user == null) return null;
    final phone = user.phone;
    return AuthSession(
      userId: user.id,
      email: user.email,
      phone: (phone == null || phone.isEmpty) ? null : phone,
    );
  }

  @override
  AuthSession? get currentSession => _map(_client.auth.currentSession);

  @override
  Stream<AuthSession?> get sessionChanges =>
      _client.auth.onAuthStateChange.map((state) => _map(state.session));

  @override
  Future<AuthSession> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth
          .signInWithPassword(email: email.trim(), password: password);
      final session = _map(response.session);
      if (session == null) throw AppFailure.unauthorized();
      return session;
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Future<void> requestLoginOtp(String phone) async {
    try {
      await _client.auth.signInWithOtp(phone: phone, shouldCreateUser: false);
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Future<AuthSession> verifyOtp({
    required String phone,
    required String code,
    required bool isSignUp,
  }) async {
    try {
      final response = await _client.auth.verifyOTP(
        phone: phone,
        token: code.trim(),
        type: sb.OtpType.sms,
      );
      final session = _map(response.session);
      if (session == null) throw AppFailure.unauthorized();
      return session;
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Future<SignUpOutcome> signUp(SignUpData data) async {
    final username = (data.username ?? '').trim();
    // Le trigger `handle_new_user` lit `prenom`, `nom` et `langue` dans
    // `raw_user_meta_data` pour créer la ligne `profiles`.
    final fullName = data.displayName.trim();
    final parts =
        fullName.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final prenom = parts.isEmpty ? '' : parts.first;
    final nom = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    final metadata = <String, dynamic>{
      'prenom': prenom,
      'nom': nom,
      'langue': data.language.code,
      if (username.isNotEmpty) 'username': username,
    };
    try {
      if (data.usesPhone) {
        await _client.auth.signUp(
          phone: data.phone,
          password: data.password,
          data: metadata,
        );
        return OtpRequired(data.phone!);
      }
      final email = (data.email ?? '').trim();
      final response = await _client.auth.signUp(
        email: email,
        password: data.password,
        data: metadata,
      );
      final session = _map(response.session);
      return session != null
          ? SignedUp(session)
          : EmailConfirmationRequired(email);
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }
}
