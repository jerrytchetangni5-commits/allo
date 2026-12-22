import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  AuthService(this._client);

  final SupabaseClient _client;

  User? get currentUser => _client.auth.currentUser;
  Session? get currentSession => _client.auth.currentSession;
  Stream<AuthState> get onAuthStateChange => _client.auth.onAuthStateChange;

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return _client.auth.signInWithPassword(email: email, password: password);
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String prenom,
    required String nom,
    required String langue,
  }) {
    return _client.auth.signUp(
      email: email,
      password: password,
      data: {
        'prenom': prenom,
        'nom': nom,
        'langue': langue,
      },
    );
  }

  Future<void> signOut() => _client.auth.signOut();
}
