import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/application/auth_controller.dart';
import '../../l10n/l10n.dart';
import '../config/env.dart';
import 'api_exception.dart';

/// The HTTP client for everything except /api/auth.
///
/// - adds the `Authorization: Bearer <token>` header to every request when logged in
/// - turns every error into an [ApiException]
/// - on 401, renews the session once with the refresh token and repeats the request once.
///   Requests that fail together share one renewal. Only a refused renewal logs the user out;
///   no connection keeps them logged in.
final dioProvider = Provider<Dio>((ref) => _createDio(ref, withSession: true));

/// The HTTP client for /api/auth: no session header, and a 401 there (wrong password, ended
/// session) is an answer for the caller, never a reason to renew or log out by itself.
final authDioProvider = Provider<Dio>((ref) => _createDio(ref, withSession: false));

/// True once the server answered 426: this app version is too old (F-16). The app then shows only
/// the update screen.
final updateRequiredProvider = NotifierProvider<UpdateRequired, bool>(UpdateRequired.new);

class UpdateRequired extends Notifier<bool> {
  @override
  bool build() => false;

  /// The store page for the update button. Google Play's address is fixed by the app ID; the App Store's
  /// comes from the server with the 426 (App:StoreUrl), and is null until the app is published there.
  String? storeUrl;

  void markRequired(Object? body) {
    final url = body is Map ? body['storeUrl'] : null;
    storeUrl = isAndroid
        ? 'https://play.google.com/store/apps/details?id=com.fitplanapp.fitplan'
        : (url is String && url.startsWith('https://') ? url : null);
    state = true;
  }

  /// The store's name for the update text.
  String get storeName => isAndroid ? 'Google Play' : 'App Store';

  static bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
}

Dio _createDio(Ref ref, {required bool withSession}) {
  late final Dio dio;
  dio = Dio(
    BaseOptions(
      baseUrl: Env.apiBaseUrl,
      connectTimeout: connectTimeout,
      // longer than the API waits for a waking database (up to 60 s, then about 20 s of retries), so it
      // ends in an answer instead of a timeout
      receiveTimeout: receiveTimeout,
      headers: {'Accept': 'application/json', 'X-App-Version': Env.appVersion},
    ),
  );

  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        // exercise names and steps come in the app's language (Phase 11C)
        options.headers['Accept-Language'] = contentLanguageFor(ref.read(languageProvider));
        // read at request time, so it always uses the current session
        final token = withSession ? ref.read(authControllerProvider).value?.accessToken : null;
        if (token != null) {
          options.headers['Authorization'] = 'Bearer $token';
          options.extra[_sentToken] = token;
        }
        handler.next(options);
      },
      onError: (error, handler) async {
        if (error.response?.statusCode == 426) ref.read(updateRequiredProvider.notifier).markRequired(error.response?.data);
        final options = error.requestOptions;
        final sentToken = options.extra[_sentToken];

        if (error.response?.statusCode == 401 && sentToken is String) {
          final auth = ref.read(authControllerProvider.notifier);
          if (options.extra[_retried] == true) {
            // a brand-new token was refused too: nothing more to try
            await auth.logout();
          } else {
            try {
              if (await auth.renewAfterUnauthorized(sentToken) != null) {
                options.extra[_retried] = true;
                return handler.resolve(await dio.fetch<dynamic>(options));
              }
            } on DioException catch (retryError) {
              return handler.reject(retryError);
            } on ApiException catch (renewError) {
              // couldn't reach the server to renew: still logged in, and the screen says why
              return handler.reject(_wrap(error, renewError));
            }
          }
        }

        handler.reject(_wrap(error, ApiException.fromDio(error)));
      },
    ),
  );

  return dio;
}

DioException _wrap(DioException error, ApiException apiError) => DioException(
      requestOptions: error.requestOptions,
      response: error.response,
      type: error.type,
      error: apiError,
    );

/// How often a failed load is tried again by itself before the screen shows the error and "Try again".
/// Riverpod's own rule is 10 times, which looks like loading forever. A timeout already waited long
/// enough, so it isn't repeated.
Duration? retryLoad(int retryCount, Object error) {
  if (error is Error || retryCount >= 2) return null;
  if (error is ApiException && error.code == ApiException.timeout) return null;
  return Duration(milliseconds: 500 * (retryCount + 1));
}

const connectTimeout = Duration(seconds: 15);
const receiveTimeout = Duration(seconds: 90);

const _sentToken = 'fitplan.sentToken';
const _retried = 'fitplan.retriedAfterRenewal';

/// Small helper so repositories can write:  `await apiCall(() => dio.get(...))`
/// and get an [ApiException] instead of a raw DioException.
Future<T> apiCall<T>(Future<T> Function() request) async {
  try {
    return await request();
  } on DioException catch (error) {
    final inner = error.error;
    throw inner is ApiException ? inner : ApiException.fromDio(error);
  }
}
