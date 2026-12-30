import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genie/app/app.dart';
import 'package:genie/core/secure_store.dart';
import 'package:genie/features/auth/auth_repository.dart';
import 'package:genie/features/auth/models.dart';
import 'package:genie/features/auth/presentation/sign_in_screen.dart';
import 'package:genie/features/auth/presentation/verify_otp_screen.dart';
import 'package:google_fonts/google_fonts.dart';

/// Keeps tokens in memory. [broken] behaves like a keystore that cannot decrypt.
class _MemoryStore implements SecureStore {
  _MemoryStore({this.broken = false});
  final bool broken;
  final _values = <String, String>{};

  Future<String?> _read(String key) async {
    if (broken) throw PlatformException(code: 'read', message: 'BadPaddingException');
    return _values[key];
  }

  @override
  Future<String?> get accessToken => _read('access');
  @override
  Future<String?> get refreshToken => _read('refresh');
  @override
  Future<String?> get deviceId => _read('device');
  @override
  Future<void> saveTokens({required String access, required String refresh}) async {
    _values['access'] = access;
    _values['refresh'] = refresh;
  }

  @override
  Future<void> setDeviceId(String id) async => _values['device'] = id;
  @override
  Future<bool> get biometricEnabled async => false;
  @override
  Future<void> setBiometricEnabled(bool v) async {}
  @override
  Future<void> clear() async => _values.clear();
}

class _FakeAuth implements AuthRepository {
  _FakeAuth({required this.emailVerified});
  final bool emailVerified;
  int codesSent = 0;

  @override
  Future<AuthResult> login({
    required String identifier,
    required String password,
    required String deviceId,
    String? deviceName,
  }) async =>
      AuthResult(
        AuthUser(
          id: 'u1',
          role: UserRole.celebrant,
          firstName: 'Ada',
          lastName: 'Obi',
          email: 'ada@example.com',
          username: 'ada',
          emailVerified: emailVerified,
        ),
        const TokenPair(accessToken: 'a', refreshToken: 'r', accessTokenExpiresIn: 900),
      );

  @override
  Future<String?> resendOtp(String email, {String purpose = 'EMAIL_VERIFY'}) async {
    codesSent += 1;
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The welcome screen animates forever, so step through frames instead of settling.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i += 1) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _signIn(WidgetTester tester, _FakeAuth auth, _MemoryStore store) async {
  // Wide, because the test font draws every letter as a full square.
  tester.view.physicalSize = const Size(1800, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      secureStoreProvider.overrideWithValue(store),
    ],
    child: const GenieApp(),
  ));
  await _frames(tester);
  await tester.tap(find.text('I already have an account'));
  await _frames(tester);
  await tester.enterText(find.byType(TextFormField).at(0), 'ada@example.com');
  await tester.enterText(find.byType(TextFormField).at(1), 'Passw0rd!');
  await tester.tap(find.text('Sign in'));
  await _frames(tester);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  // A phone with no biometrics enrolled.
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/local_auth'),
          (call) async => call.method == 'getAvailableBiometrics' ? <String>[] : false,
        );
  });

  testWidgets('signing in with an unverified email moves on to the code screen', (tester) async {
    final auth = _FakeAuth(emailVerified: false);
    await _signIn(tester, auth, _MemoryStore());

    expect(find.byType(VerifyOtpScreen), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
    expect(find.text('Enter the 6-digit code we sent to ada@example.com.'), findsOneWidget);
    expect(auth.codesSent, 1);
  });

  testWidgets('a failure that is not from the server still shows a message', (tester) async {
    await _signIn(tester, _FakeAuth(emailVerified: true), _MemoryStore(broken: true));

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.textContaining('could not sign you in'), findsOneWidget);
  });
}
