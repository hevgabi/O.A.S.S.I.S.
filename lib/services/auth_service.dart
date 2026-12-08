import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/app_user.dart';

enum AuthFailure {
  invalidCredentials,
  accountNotActivated,
  accountDisabled,
  invalidActivationCode,
  signedOut,
  network,
  backend,
}

class AuthResult {
  const AuthResult.success(this.user, {this.email}) : failure = null;

  const AuthResult.failure(this.failure, {this.email}) : user = null;

  final AppUser? user;
  final AuthFailure? failure;
  final String? email;

  bool get isSuccess => user != null && failure == null;
}

/// Contract for the approved authentication backend.
///
/// A production implementation must authenticate only provisioned accounts,
/// return the account status, and persist its own session securely.
abstract interface class AuthBackend {
  Future<AuthResult> signIn({required String email, required String password});

  Future<AuthResult> activateStudent({
    required String email,
    required String activationCode,
    required String password,
  });

  /// Returns null on success.
  Future<AuthFailure?> changePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  });

  Future<AppUser?> refreshSession();

  Future<void> signOut();
}

/// Temporary demo implementation. Keep it until the approved backend is ready.
class DemoAuthBackend implements AuthBackend {
  final Map<String, _DemoAccount> _accounts = {
    'admin@mail.com': _DemoAccount(
      id: 'demo-admin',
      role: AppUserRole.admin,
      status: AccountStatus.active,
      password: '123',
    ),
    'student@mail.com': _DemoAccount(
      id: 'demo-student',
      role: AppUserRole.student,
      status: AccountStatus.active,
      password: '123',
    ),
    'provisioned@mail.com': _DemoAccount(
      id: 'demo-provisioned-student',
      role: AppUserRole.student,
      status: AccountStatus.provisioned,
    ),
    'disabled@mail.com': _DemoAccount(
      id: 'demo-disabled-student',
      role: AppUserRole.student,
      status: AccountStatus.disabled,
      password: '123',
    ),
  };

  @override
  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final account = _accounts[normalizedEmail];
    if (account == null) {
      return const AuthResult.failure(AuthFailure.invalidCredentials);
    }
    if (account.status == AccountStatus.provisioned) {
      return AuthResult.success(account.toUser(normalizedEmail));
    }
    if (account.password != password) {
      return const AuthResult.failure(AuthFailure.invalidCredentials);
    }

    return AuthResult.success(account.toUser(normalizedEmail));
  }

  /// Codes issued by the demo AdminService, by email, without the dash.
  static final Map<String, String> issuedCodes = {};

  @override
  Future<AuthResult> activateStudent({
    required String email,
    required String activationCode,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final issued = issuedCodes[normalizedEmail];
    final code = activationCode.trim().toUpperCase().replaceAll('-', '');
    final codeMatches = activationCode == 'OASSIS-123' || code == issued;
    final account = issued == null
        ? _accounts[normalizedEmail]
        : _accounts.putIfAbsent(
            normalizedEmail,
            () => _DemoAccount(
              id: 'demo-$normalizedEmail',
              role: AppUserRole.student,
              status: AccountStatus.provisioned,
            ),
          );
    if (account == null || !codeMatches) {
      return const AuthResult.failure(AuthFailure.invalidActivationCode);
    }
    if (account.status == AccountStatus.disabled) {
      return const AuthResult.failure(AuthFailure.accountDisabled);
    }
    if (account.status != AccountStatus.provisioned && code != issued) {
      return const AuthResult.failure(AuthFailure.invalidActivationCode);
    }

    account
      ..password = password
      ..status = AccountStatus.active;
    issuedCodes.remove(normalizedEmail);
    return AuthResult.success(account.toUser(normalizedEmail));
  }

  @override
  Future<AuthFailure?> changePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async {
    final account = _accounts[email]!;
    if (account.password != currentPassword) {
      return AuthFailure.invalidCredentials;
    }
    account.password = newPassword;
    return null;
  }

  @override
  Future<AppUser?> refreshSession() async => null;

  @override
  Future<void> signOut() async {}
}

/// Supabase implementation of the approved account flow.
class SupabaseAuthBackend implements AuthBackend {
  const SupabaseAuthBackend(this._client);

  final SupabaseClient _client;

  @override
  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      if (response.user == null) {
        return const AuthResult.failure(AuthFailure.invalidCredentials);
      }
      return AuthResult.success(await _getProfile());
    } on AuthException {
      return const AuthResult.failure(AuthFailure.invalidCredentials);
    } on PostgrestException catch (error) {
      await _client.auth.signOut();
      return AuthResult.failure(_failureFor(error), email: email.trim());
    } catch (_) {
      return const AuthResult.failure(AuthFailure.network);
    }
  }

  /// Checks the Admin-issued code in the activate-student Edge Function, which
  /// creates the Auth account with [password], then signs the Student in.
  @override
  Future<AuthResult> activateStudent({
    required String email,
    required String activationCode,
    required String password,
  }) async {
    try {
      await _client.functions.invoke(
        'activate-student',
        body: {
          'email': email.trim(),
          'code': activationCode.trim(),
          'password': password,
        },
      );
    } on FunctionException catch (error) {
      return AuthResult.failure(
        error.status == 400
            ? AuthFailure.invalidActivationCode
            : AuthFailure.backend,
      );
    } catch (_) {
      return const AuthResult.failure(AuthFailure.network);
    }
    final result = await signIn(email: email, password: password);
    if (result.isSuccess) await _signOutOtherDevices();
    return result;
  }

  /// Signing in again proves the Student knows the current password.
  @override
  Future<AuthFailure?> changePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      await _client.auth.signInWithPassword(
        email: email,
        password: currentPassword,
      );
    } on AuthRetryableFetchException {
      return AuthFailure.network;
    } on AuthException {
      return AuthFailure.invalidCredentials;
    } catch (_) {
      return AuthFailure.network;
    }
    try {
      await _client.auth.updateUser(UserAttributes(password: newPassword));
    } on AuthRetryableFetchException {
      return AuthFailure.network;
    } catch (_) {
      return AuthFailure.backend;
    }
    await _signOutOtherDevices();
    return null;
  }

  /// After a new password, so someone who knew the old one loses access.
  Future<void> _signOutOtherDevices() async {
    try {
      await _client.auth.signOut(scope: SignOutScope.others);
    } catch (_) {
      // The password is already changed, so this is not a failure to report.
    }
  }

  @override
  Future<AppUser?> refreshSession() async {
    final session = _client.auth.currentSession;
    if (session == null) return null;
    try {
      if (session.isExpired) {
        final refreshed = await _client.auth.refreshSession();
        if (refreshed.session == null) return null;
      }
      return await _getProfile();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> signOut() => _client.auth.signOut();

  Future<AppUser> _getProfile() async {
    final response = await _client.rpc('get_my_profile');
    final profile = Map<String, dynamic>.from(response as Map);
    final role = profile['role'] as String;
    final status = profile['account_status'] as String;
    return AppUser(
      id: profile['profile_id'] as String,
      email: profile['email'] as String,
      studentId: profile['student_id'] as String?,
      role: role == 'admin' ? AppUserRole.admin : AppUserRole.student,
      status: switch (status) {
        'active' => AccountStatus.active,
        'disabled' => AccountStatus.disabled,
        _ => AccountStatus.provisioned,
      },
    );
  }

  AuthFailure _failureFor(PostgrestException error) {
    if (error.code == '42501') return AuthFailure.accountDisabled;
    if (error.code == 'P0002') return AuthFailure.accountNotActivated;
    if (error.code == '22023') return AuthFailure.invalidActivationCode;
    return AuthFailure.backend;
  }
}

class AuthService {
  AuthService({AuthBackend? backend}) : _backend = backend ?? DemoAuthBackend();

  static final AuthService instance = AuthService();

  AuthBackend _backend;

  AppUser? _currentUser;

  AppUser? get currentUser => _currentUser;

  bool get isSignedIn => _currentUser != null;

  bool get isAdmin => _currentUser?.role == AppUserRole.admin;

  bool get isStudent => _currentUser?.role == AppUserRole.student;

  void configureBackend(AuthBackend backend) {
    _currentUser = null;
    _backend = backend;
  }

  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final result = await _backend.signIn(email: email, password: password);
      final user = result.user;
      if (user == null) {
        _currentUser = null;
        return result;
      }

      if (user.status == AccountStatus.provisioned) {
        _currentUser = null;
        return AuthResult.failure(
          AuthFailure.accountNotActivated,
          email: user.email,
        );
      }
      if (user.status == AccountStatus.disabled) {
        _currentUser = null;
        return const AuthResult.failure(AuthFailure.accountDisabled);
      }

      _currentUser = user;
      return AuthResult.success(user);
    } on AuthNetworkException {
      _currentUser = null;
      return const AuthResult.failure(AuthFailure.network);
    } catch (_) {
      _currentUser = null;
      return const AuthResult.failure(AuthFailure.backend);
    }
  }

  Future<AuthResult> activateStudent({
    required String email,
    required String activationCode,
    required String password,
  }) async {
    try {
      final result = await _backend.activateStudent(
        email: email,
        activationCode: activationCode,
        password: password,
      );
      final user = result.user;
      if (user == null) return result;
      if (user.status == AccountStatus.disabled) {
        return const AuthResult.failure(AuthFailure.accountDisabled);
      }
      if (user.status != AccountStatus.active) {
        return AuthResult.failure(
          AuthFailure.accountNotActivated,
          email: user.email,
        );
      }
      _currentUser = user;
      return AuthResult.success(user);
    } on AuthNetworkException {
      return const AuthResult.failure(AuthFailure.network);
    } catch (_) {
      return const AuthResult.failure(AuthFailure.backend);
    }
  }

  /// Changes the password of the signed-in user. Returns null on success.
  Future<AuthFailure?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _currentUser;
    if (user == null) return AuthFailure.signedOut;
    return _backend.changePassword(
      email: user.email,
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
  }

  Future<bool> refreshSession() async {
    try {
      final user = await _backend.refreshSession();
      if (user == null || !user.isActive) {
        _currentUser = null;
        return false;
      }
      _currentUser = user;
      return true;
    } catch (_) {
      _currentUser = null;
      return false;
    }
  }

  Future<void> signOut() async {
    _currentUser = null;
    try {
      await _backend.signOut();
    } catch (_) {
      // The local protected state is already cleared even if remote sign-out fails.
    }
  }
}

/// Backends throw this when a request could not reach the service.
class AuthNetworkException implements Exception {
  const AuthNetworkException();
}

class _DemoAccount {
  _DemoAccount({
    required this.id,
    required this.role,
    required this.status,
    this.password,
  });

  final String id;
  final AppUserRole role;
  AccountStatus status;
  String? password;

  AppUser toUser(String email) =>
      AppUser(id: id, email: email, role: role, status: status);
}
