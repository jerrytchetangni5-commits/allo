import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/utils/validators.dart';
import 'package:allo/features/auth/models/auth_models.dart';
import 'package:allo/features/auth/repositories/auth_repository.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (AlloConfig.isDemo) {
    return DemoAuthRepository(ref.watch(demoBackendProvider));
  }
  return SupabaseAuthRepository(requireSupabase(ref).client);
});

// ═══ Session ════════════════════════════════════════════════════════════════

enum SignOutReason { userRequested, sessionExpired }

@immutable
sealed class AuthSessionState {
  const AuthSessionState();
}

final class AuthSignedOut extends AuthSessionState {
  const AuthSignedOut({this.reason});

  final SignOutReason? reason;
}

final class AuthSignedIn extends AuthSessionState {
  const AuthSignedIn(this.session);

  final AuthSession session;
}

/// Session de l'utilisateur, gérée à UN seul endroit. Supabase restaure la
/// session au démarrage ; une fin de session inattendue est signalée comme
/// « session expirée » pour proposer de se reconnecter.
class AuthSessionNotifier extends Notifier<AuthSessionState> {
  StreamSubscription<AuthSession?>? _subscription;
  bool _manualSignOut = false;

  @override
  AuthSessionState build() {
    final repository = ref.watch(authRepositoryProvider);
    _subscription = repository.sessionChanges.listen(_onSession);
    ref.onDispose(() => _subscription?.cancel());
    final session = repository.currentSession;
    return session == null ? const AuthSignedOut() : AuthSignedIn(session);
  }

  void _onSession(AuthSession? session) {
    if (session != null) {
      state = AuthSignedIn(session);
      return;
    }
    final wasSignedIn = state is AuthSignedIn;
    state = AuthSignedOut(
      reason: _manualSignOut
          ? SignOutReason.userRequested
          : (wasSignedIn ? SignOutReason.sessionExpired : null),
    );
    _manualSignOut = false;
  }

  /// Déconnexion volontaire : la session est fermée côté source de données.
  Future<void> signOut() async {
    _manualSignOut = true;
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (_) {
      _manualSignOut = false;
      rethrow;
    }
  }
}

final authSessionProvider =
    NotifierProvider<AuthSessionNotifier, AuthSessionState>(
  AuthSessionNotifier.new,
);

/// Identifiant de l'utilisateur connecté, ou null.
final currentUserIdProvider = Provider<String?>((ref) {
  final auth = ref.watch(authSessionProvider);
  return auth is AuthSignedIn ? auth.session.userId : null;
});

// ═══ Formulaires de connexion et d'inscription ══════════════════════════════

enum AuthMode { login, signUp }

enum AuthMethod { email, phone }

@immutable
class AuthFormState {
  const AuthFormState({
    this.mode = AuthMode.login,
    this.method = AuthMethod.email,
    this.loading = false,
    this.failure,
    this.notice,
    this.otpPhone,
    this.otpIsSignUp = false,
  });

  final AuthMode mode;
  final AuthMethod method;
  final bool loading;
  final AppFailure? failure;

  /// Information (pas une erreur) : e-mail de confirmation envoyé, session
  /// expirée…
  final String? notice;

  /// Numéro auquel un code a été envoyé : l'écran affiche alors la saisie du code.
  final String? otpPhone;
  final bool otpIsSignUp;

  bool get inOtpStep => otpPhone != null;

  AuthFormState copyWith({
    AuthMode? mode,
    AuthMethod? method,
    bool? loading,
    AppFailure? failure,
    bool clearFailure = false,
    String? notice,
    bool clearNotice = false,
    String? otpPhone,
    bool? otpIsSignUp,
    bool clearOtp = false,
  }) {
    return AuthFormState(
      mode: mode ?? this.mode,
      method: method ?? this.method,
      loading: loading ?? this.loading,
      failure: clearFailure ? null : (failure ?? this.failure),
      notice: clearNotice ? null : (notice ?? this.notice),
      otpPhone: clearOtp ? null : (otpPhone ?? this.otpPhone),
      otpIsSignUp: clearOtp ? false : (otpIsSignUp ?? this.otpIsSignUp),
    );
  }
}

/// Logique des écrans d'authentification. Les widgets ne parlent qu'à elle.
class AuthFormController extends Notifier<AuthFormState> {
  bool _alive = true;

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  AuthFormState build() {
    _alive = true;
    ref.onDispose(() => _alive = false);
    final auth = ref.read(authSessionProvider);
    if (auth is AuthSignedOut && auth.reason == SignOutReason.sessionExpired) {
      return const AuthFormState(
        notice: 'Votre session a expiré. Reconnectez-vous pour continuer.',
      );
    }
    return const AuthFormState();
  }

  void setMode(AuthMode mode) {
    state = state.copyWith(
      mode: mode,
      clearFailure: true,
      clearNotice: true,
      clearOtp: true,
    );
  }

  void setMethod(AuthMethod method) {
    state = state.copyWith(
      method: method,
      clearFailure: true,
      clearNotice: true,
      clearOtp: true,
    );
  }

  void clearFailure() {
    if (state.failure != null) state = state.copyWith(clearFailure: true);
  }

  void backFromOtp() {
    state = state.copyWith(clearOtp: true, clearFailure: true);
  }

  Future<void> signInWithEmail(String email, String password) async {
    if (state.loading) return;
    state = state.copyWith(loading: true, clearFailure: true, clearNotice: true);
    try {
      await _repository.signInWithEmail(email: email, password: password);
      if (_alive) state = state.copyWith(loading: false);
    } catch (error) {
      if (_alive) {
        state = state.copyWith(loading: false, failure: AppFailure.from(error));
      }
    }
  }

  Future<void> requestLoginOtp(String phone) async {
    if (state.loading) return;
    state = state.copyWith(loading: true, clearFailure: true, clearNotice: true);
    final normalized = Validators.normalizePhone(phone);
    try {
      await _repository.requestLoginOtp(normalized);
      if (_alive) {
        state = state.copyWith(
          loading: false,
          otpPhone: normalized,
          otpIsSignUp: false,
        );
      }
    } catch (error) {
      if (_alive) {
        state = state.copyWith(loading: false, failure: AppFailure.from(error));
      }
    }
  }

  Future<void> signUp(SignUpData data) async {
    if (state.loading) return;
    state = state.copyWith(loading: true, clearFailure: true, clearNotice: true);
    try {
      final outcome = await _repository.signUp(data);
      if (!_alive) return;
      switch (outcome) {
        case SignedUp():
          state = state.copyWith(loading: false);
        case OtpRequired(:final phone):
          state = state.copyWith(
            loading: false,
            otpPhone: phone,
            otpIsSignUp: true,
          );
        case EmailConfirmationRequired(:final email):
          state = state.copyWith(
            loading: false,
            mode: AuthMode.login,
            method: AuthMethod.email,
            notice: 'Un e-mail de confirmation a été envoyé à $email. '
                'Cliquez sur le lien qu’il contient, puis connectez-vous.',
          );
      }
    } catch (error) {
      if (_alive) {
        state = state.copyWith(loading: false, failure: AppFailure.from(error));
      }
    }
  }

  Future<void> verifyOtp(String code) async {
    final phone = state.otpPhone;
    if (phone == null || state.loading) return;
    state = state.copyWith(loading: true, clearFailure: true);
    try {
      await _repository.verifyOtp(
        phone: phone,
        code: code,
        isSignUp: state.otpIsSignUp,
      );
      if (_alive) state = state.copyWith(loading: false, clearOtp: true);
    } catch (error) {
      if (_alive) {
        state = state.copyWith(loading: false, failure: AppFailure.from(error));
      }
    }
  }

  /// Renvoie le code SMS (connexion uniquement : pour une inscription, on
  /// revient au formulaire).
  Future<void> resendOtp() async {
    final phone = state.otpPhone;
    if (phone == null || state.otpIsSignUp) return;
    await requestLoginOtp(phone);
  }
}

final authFormProvider =
    NotifierProvider.autoDispose<AuthFormController, AuthFormState>(
  AuthFormController.new,
);
