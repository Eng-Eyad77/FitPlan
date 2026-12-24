import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fitplan_app/core/network/api_exception.dart';
import 'package:fitplan_app/core/storage/session_storage.dart';
import 'package:fitplan_app/features/auth/domain/auth_session.dart';
import 'package:fitplan_app/features/home/presentation/home_screen.dart';
import 'package:fitplan_app/features/plans/data/plans_repository.dart';
import 'package:fitplan_app/features/plans/domain/workout_plan.dart';
import 'package:fitplan_app/features/profile/data/profile_repository.dart';
import 'package:fitplan_app/features/profile/domain/profile.dart';
import 'package:fitplan_app/features/session/data/sessions_repository.dart';
import 'package:fitplan_app/features/session/domain/workout_session.dart';
import 'package:fitplan_app/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

// Home must not say "no plans" or "no workouts" before the server has answered.

/// Every request waits for [answer]; while [offline] it fails instead.
class _Server {
  final answer = Completer<void>();
  var offline = false;
  var plans = <WorkoutPlan>[];

  Future<T> reply<T>(T Function() value) async {
    await answer.future;
    if (offline) throw const ApiException(code: ApiException.networkError, message: 'offline');
    return value();
  }
}

class _Plans extends PlansRepository {
  _Plans(this.server) : super(Dio());
  final _Server server;

  @override
  Future<List<WorkoutPlan>> getPlans() => server.reply(() => server.plans);
}

class _Sessions extends SessionsRepository {
  _Sessions(this.server) : super(Dio());
  final _Server server;

  @override
  Future<WorkoutSession?> getActive() => server.reply(() => null);

  @override
  Future<HistoryPage> getHistory({int page = 1, int pageSize = 20, DateTime? since}) =>
      server.reply(() => const HistoryPage(items: [], page: 1, totalPages: 1));
}

class _Profiles extends ProfileRepository {
  _Profiles(this.server) : super(Dio());
  final _Server server;

  @override
  Future<Profile> getProfile() => server.reply(
      () => Profile(id: 'u', username: 'u', email: '', createdAt: DateTime(2026), updatedAt: DateTime(2026)));
}

class _NoAuth extends SessionStorage {
  _NoAuth() : super(const FlutterSecureStorage());

  @override
  Future<AuthSession?> read() async => null;
}

Future<void> _open(WidgetTester tester, _Server server) async {
  // wide, because the test font is much wider than the real one
  await tester.binding.setSurfaceSize(const Size(600, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ProviderScope(
    overrides: [
      plansRepositoryProvider.overrideWithValue(_Plans(server)),
      sessionsRepositoryProvider.overrideWithValue(_Sessions(server)),
      profileRepositoryProvider.overrideWithValue(_Profiles(server)),
      sessionStorageProvider.overrideWithValue(_NoAuth()),
    ],
    child: const MaterialApp(home: HomeScreen()),
  ));
  await _settle(tester);
}

/// The spinner never stops, so pumpAndSettle would not finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final plan = WorkoutPlan(
      id: 'p', name: 'Push day', createdAt: DateTime(2026), updatedAt: DateTime(2026), exerciseCount: 3);

  testWidgets('shows loading, then the plan', (tester) async {
    final server = _Server()..plans = [plan];
    await _open(tester, server);

    expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
    expect(find.text(l10n.makeFirstPlan), findsNothing);
    expect(find.text(l10n.noWorkoutsYet), findsNothing);

    server.answer.complete();
    await _settle(tester);

    expect(find.text('Push day'), findsOneWidget);
    expect(find.text(l10n.noWorkoutsYet), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a new user still gets "make your first plan"', (tester) async {
    await _open(tester, _Server()..answer.complete());

    expect(find.text(l10n.makeFirstPlan), findsOneWidget);
    expect(find.text(l10n.noWorkoutsYet), findsOneWidget);
  });

  testWidgets('a failed load says so, and one "Try again" reloads both cards', (tester) async {
    final server = _Server()
      ..plans = [plan]
      ..offline = true
      ..answer.complete();
    await _open(tester, server);
    // past several automatic retries: the error stays up
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);

    expect(find.textContaining("Can't reach the server"), findsOneWidget);
    expect(find.text(l10n.tryAgain), findsNWidgets(2));
    expect(find.text(l10n.makeFirstPlan), findsNothing);
    expect(find.text(l10n.noWorkoutsYet), findsNothing);

    server.offline = false;
    await tester.tap(find.text(l10n.tryAgain).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Push day'), findsOneWidget);
    expect(find.text(l10n.noWorkoutsYet), findsOneWidget);
  });
}
