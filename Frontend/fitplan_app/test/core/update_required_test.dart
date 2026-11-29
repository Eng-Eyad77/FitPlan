import 'package:dio/dio.dart';
import 'package:fitplan_app/core/config/env.dart';
import 'package:fitplan_app/core/network/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every request with [status] and records the X-App-Version it was sent.
class _Server implements HttpClientAdapter {
  _Server(this.status);

  final int status;
  String? sentVersion;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    sentVersion = options.headers['X-App-Version'] as String?;
    return ResponseBody.fromString('{"status":$status,"errorCode":"UpdateRequired","title":"old","storeUrl":"https://apps.apple.com/app/id1"}', status,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
  }

  @override
  void close({bool force = false}) {}
}

Future<bool> _mustUpdateAfter(int status, {_Server? server}) async {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final dio = container.read(authDioProvider)..httpClientAdapter = server ?? _Server(status);
  try {
    await dio.get<dynamic>('/anything');
  } on DioException catch (_) {}
  return container.read(updateRequiredProvider);
}

void main() {
  test('every request says which app version sent it', () async {
    final server = _Server(200);
    await _mustUpdateAfter(200, server: server);
    expect(server.sentVersion, Env.appVersion);
  });

  test('a 426 answer switches the app to the update screen, with the store link', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final dio = container.read(authDioProvider)..httpClientAdapter = _Server(426);
    try {
      await dio.get<dynamic>('/anything');
    } on DioException catch (_) {}
    expect(container.read(updateRequiredProvider), isTrue);
    expect(container.read(updateRequiredProvider.notifier).storeUrl, 'https://apps.apple.com/app/id1');
  });

  test('other errors leave the app as it is', () async {
    expect(await _mustUpdateAfter(500), isFalse);
  });
}
