import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:xpense_traker/features/backup/data/google_auth.dart';

/// A scriptable stand-in for the Android Google plugin, installed under the
/// real `GoogleSignIn` so the production `GoogleIdentity` code runs unchanged.
/// It counts every call, in particular [lightweightCalls], which must stay zero.
class FakeGooglePlatform extends GoogleSignInPlatform {
  int initCalls = 0;
  int lightweightCalls = 0;
  int authenticateCalls = 0;
  int signOutCalls = 0;
  final authorizations = <AuthorizationRequestDetails>[];

  /// Thrown by the next [authenticate] when set.
  Object? authenticateError;
  GoogleSignInUserData user = const GoogleSignInUserData(
    email: 'ada@gmail.com',
    id: 'g1',
    displayName: 'Ada',
  );
  String? idToken = 'id-token';

  /// The access token a silent request returns; null means "no grant yet".
  String? accessToken;

  /// What an interactive request does when there is no grant: grant, cancel or
  /// throw [authorizeError].
  bool grantOnPrompt = true;
  bool cancelOnPrompt = false;
  Object? authorizeError;

  /// Thrown by every authorization request, prompting or not.
  Object? silentError;

  /// Installs this as the platform and forgets the previous initialisation.
  void install() {
    GoogleSignInPlatform.instance = this;
    GoogleIdentity.resetForTest();
  }

  @override
  Future<void> init(InitParameters params) async => initCalls++;

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) {
    lightweightCalls++;
    return Future.value();
  }

  @override
  bool supportsAuthenticate() => true;

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    authenticateCalls++;
    final e = authenticateError;
    if (e != null) throw e;
    return AuthenticationResults(
      user: user,
      authenticationTokens: AuthenticationTokenData(idToken: idToken),
    );
  }

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    authorizations.add(params.request);
    final s = silentError;
    if (s != null) throw s;
    final token = accessToken;
    if (token != null) return ClientAuthorizationTokenData(accessToken: token);
    if (!params.request.promptIfUnauthorized) return null;
    final e = authorizeError;
    if (e != null) throw e;
    if (cancelOnPrompt) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
    }
    if (!grantOnPrompt) return null;
    accessToken = 'granted-token';
    return ClientAuthorizationTokenData(accessToken: accessToken!);
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async {}

  @override
  Future<void> signOut(SignOutParams params) async => signOutCalls++;

  @override
  Future<void> disconnect(DisconnectParams params) async {}
}
