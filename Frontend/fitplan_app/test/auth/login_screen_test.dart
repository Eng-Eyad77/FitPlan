import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fitplan_app/core/network/api_client.dart';
import 'package:fitplan_app/core/network/api_exception.dart';
import 'package:fitplan_app/core/storage/session_storage.dart';
import 'package:fitplan_app/features/auth/data/auth_repository.dart';
import 'package:fitplan_app/features/auth/domain/auth_session.dart';
import 'package:fitplan_app/features/auth/presentation/login_screen.dart';
import 'package:fitplan_app/l10n/l10n.dart';
import 'package:fitplan_app/shared/widgets/loading_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

// App Review saw a slow login as "loaded indefinitely": the screen must say what it waits for.

class _SlowRepository extends AuthRepository {
  _SlowRepository() : super(Dio());

  final answer = Completer<AuthSession>();

  @override
  Future<AuthSession> login({required String login, required String password}) => answer.future;
}

class _NoAuth extends SessionStorage {
  _NoAuth() : super(const FlutterSecureStorage());

  @override
  Future<AuthSession?> read() async => null;
}

void main() {
  testWidgets('a slow login says it is connecting, and stops when the answer comes', (tester) async {
    final repository = _SlowRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repository),
        sessionStorageProvider.overrideWithValue(_NoAuth()),
      ],
      child: const MaterialApp(home: LoginScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'someone');
    await tester.enterText(find.byType(TextFormField).last, 'some-password');
    await tester.ensureVisible(find.text(l10n.logIn));
    await tester.tap(find.text(l10n.logIn));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l10n.connectingToServer), findsNothing);

    await tester.pump(SlowServerNote.delay);
    await tester.pump();
    expect(find.text(l10n.connectingToServer), findsOneWidget);

    repository.answer.completeError(const ApiException(code: ApiException.timeout, message: 'slow'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.connectingToServer), findsNothing);
    expect(find.text(l10n.errTimeout), findsOneWidget);
  });

  test('a failed load is retried twice, a timeout never', () {
    const offline = ApiException(code: ApiException.networkError, message: '');
    const timeout = ApiException(code: ApiException.timeout, message: '');
    expect(retryLoad(0, offline), isNotNull);
    expect(retryLoad(1, offline), isNotNull);
    expect(retryLoad(2, offline), isNull);
    expect(retryLoad(0, timeout), isNull);
  });
}
