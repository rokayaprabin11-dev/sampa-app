import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sampada/core/network/network_exceptions.dart';
import 'package:sampada/core/services/notification_service.dart';
import 'package:sampada/data/repositories/auth_repository.dart';

class AuthProvider with ChangeNotifier {
  final AuthRepository _repository;
  User? _user;
  bool _isLoading = false;
  bool _isInitialized = false;
  String? _error;

  AuthProvider({required AuthRepository repository}) : _repository = repository {
    _init();
  }

  Future<void> _init() async {
    // Check initial current user immediately
    _user = _repository.currentUser;
    
    _repository.authStateChanges.listen((user) async {
      _user = user;
      if (user != null) {
        // Email/password users who haven't verified yet — force sign-out.
        final isGoogleProvider = user.providerData.any((p) => p.providerId == 'google.com');
        if (!isGoogleProvider && !user.emailVerified) {
          await _repository.signOut();
          _user = null;
          _isInitialized = true;
          notifyListeners();
          return;
        }

        try {
          final stored = await _repository.getToken();
          if (!_isTokenValidAndFresh(stored)) {
            await _repository.syncWithBackend();
          }
        } on ServerException catch (e) {
          // 401/403 = account disabled, banned, or email not verified on backend.
          if (e.statusCode == 401 || e.statusCode == 403) {
            debugPrint('Account revoked/disabled (${e.statusCode}). Forcing logout.');
            await _repository.signOut();
            _user = null;
          } else {
            debugPrint('Error syncing with backend on init: $e');
          }
        } catch (e) {
          debugPrint('Error syncing with backend on init: $e');
        }
      }
      _isInitialized = true;
      notifyListeners();
    });

    // Fallback safety: if Firebase doesn't emit a user within 2 seconds, 
    // mark as initialized anyway to prevent splash lock.
    Future.delayed(const Duration(seconds: 10), () {
      if (!_isInitialized) {
        _isInitialized = true;
        notifyListeners();
      }
    });
  }

  User? get user => _user;
  bool get isLoading => _isLoading;
  bool get isInitialized => _isInitialized;
  String? get error => _error;
  bool get isAuthenticated => _user != null;
  bool get isEmailVerified => _user?.emailVerified ?? false;
  bool get isGoogleUser => _user?.providerData.any((p) => p.providerId == 'google.com') ?? false;

  Future<void> sendEmailVerification() async {
    if (_user != null && !_user!.emailVerified) {
      await _user!.sendEmailVerification();
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      await _repository.sendPasswordResetEmail(email);
    } catch (e) {
      _error = _handleAuthError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> login(String email, String password) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final credential = await _repository.signInWithEmail(email, password);
      final user = credential.user;

      // Reload to get latest emailVerified status from Firebase.
      await user?.reload();
      final freshUser = _repository.currentUser;

      if (freshUser != null && !freshUser.emailVerified) {
        await _repository.signOut();
        _user = null;
        _error = 'Please verify your email before logging in. Check your inbox for the verification link.';
        return;
      }

      _user = freshUser;

      await NotificationService().syncAfterLogin();
    } catch (e) {
      _error = _handleAuthError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> register(String email, String password, {String? fullName}) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final credential = await _repository.signUpWithEmail(email, password);
      _user = credential.user;

      if (fullName != null && _user != null) {
        await _user!.updateDisplayName(fullName);
        await _user!.reload();
        _user = _repository.currentUser;
      }

      // Send verification email
      await sendEmailVerification();
    } catch (e) {
      _error = _handleAuthError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> signInWithGoogle() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final credential = await _repository.signInWithGoogle();
      _user = credential.user;
      await NotificationService().syncAfterLogin();
    } on GoogleSignInException catch (e) {
      // Credential Manager reports a signing-certificate/OAuth mismatch as a
      // provider or client configuration error. Expose a useful message to the
      // user instead of the opaque Android `GetCredentialResponse` log line.
      _error = switch (e.code) {
        GoogleSignInExceptionCode.canceled => null,
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          'Google Sign-In is not configured for this app build. Please contact support.',
        GoogleSignInExceptionCode.uiUnavailable =>
          'Google Sign-In is unavailable on this device. Please use email and password.',
        _ => 'Google Sign-In could not be completed. Please try again.',
      };
    } catch (e) {
      _error = _handleAuthError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateProfile({String? displayName, String? email, String? password}) async {
    if (_user == null) return;
    
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      debugPrint('Starting profile update. Re-authenticating...');
      
      // Re-auth only needed for email/password users
      if (!isGoogleUser) {
        if (password == null || password.isEmpty) {
          throw FirebaseAuthException(
            code: 'wrong-password',
            message: 'Password is required to confirm changes.',
          );
        }
        final credential = EmailAuthProvider.credential(
          email: _user!.email!,
          password: password,
        );
        await _user!.reauthenticateWithCredential(credential);
      }

      // 2. Only if re-auth is successful, perform updates
      if (displayName != null && displayName != _user!.displayName) {
        debugPrint('Updating display name to: $displayName');
        await _user!.updateDisplayName(displayName);
      }

      if (email != null && email != _user!.email) {
        debugPrint('Updating email to: $email');
        await _user!.verifyBeforeUpdateEmail(email);
        _error = 'A verification email has been sent to $email. Please verify it to complete the change.';
      }

      await _user!.reload();
      _user = FirebaseAuth.instance.currentUser;
      debugPrint('Profile update process completed successfully.');
      notifyListeners();
    } catch (e) {
      debugPrint('Profile update failed: $e');
      _error = _handleAuthError(e);
      notifyListeners();
      rethrow; // Ensure UI can catch this
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updatePhotoUrl(String photoUrl) async {
    if (_user == null) return;
    try {
      await _user!.updatePhotoURL(photoUrl);
      await _user!.reload();
      _user = FirebaseAuth.instance.currentUser;
      notifyListeners();
    } catch (e) {
      debugPrint('updatePhotoUrl failed: $e');
    }
  }

  // Returns true if the stored Django JWT has > 2 min remaining.
  bool _isTokenValidAndFresh(String? token) {
    if (token == null || token.isEmpty) return false;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      ) as Map<String, dynamic>;
      final exp = payload['exp'] as int?;
      if (exp == null) return false;
      return DateTime.now().isBefore(
        DateTime.fromMillisecondsSinceEpoch(exp * 1000)
            .subtract(const Duration(minutes: 2)),
      );
    } catch (_) {
      return false;
    }
  }

  String _handleAuthError(dynamic e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'user-not-found':
          return 'No user found for that email.';
        case 'wrong-password':
          return 'Wrong password provided.';
        case 'email-already-in-use':
          return 'The account already exists for that email.';
        case 'invalid-email':
          return 'The email address is not valid.';
        case 'weak-password':
          return 'The password is too weak.';
        case 'invalid-credential':
          return 'The password you entered is incorrect. Please try again.';
        default:
          return 'Authentication failed: ${e.message}';
      }
    }
    return e.toString();
  }

  Future<void> logout() async {
    _isLoading = true;
    notifyListeners();
    try {
      await _repository.signOut();
      _user = null;
    } catch (e) {
      _error = 'Logout failed: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> deleteAccount({String? password}) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      if (isGoogleUser) {
        await _repository.reAuthWithGoogle();
      } else {
        final credential = EmailAuthProvider.credential(
          email: _user!.email!,
          password: password!,
        );
        await _user!.reauthenticateWithCredential(credential);
      }
      await _repository.deleteAccount();
      _user = null;
    } catch (e) {
      _error = _handleAuthError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}






