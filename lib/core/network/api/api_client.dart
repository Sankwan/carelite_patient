import 'dart:async';

import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../../config/env.dart';
import 'api_contract.dart';
import 'token_store.dart';

/// How an attempt to renew the session ended.
enum _Refresh { renewed, rejected, unavailable }

/// Thin Dio wrapper that attaches the access token and transparently
/// refreshes it once on a 401.
///
/// Replaces the role Supabase's SDK played: it owned session persistence and
/// silent refresh. Everything here is that job, done explicitly.
class ApiClient {
  ApiClient({required TokenStore tokenStore, Dio? dio})
      : _tokenStore = tokenStore,
        _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = Env.djangoApiBaseUrl
      ..connectTimeout = const Duration(seconds: 15)
      ..receiveTimeout = const Duration(seconds: 20)
      // Never throw on a status code: every caller maps status to a Result,
      // so a 400 is data, not an exception to unwind through.
      ..validateStatus = ((int? _) => true)
      ..headers['Content-Type'] = 'application/json';

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (!options.extra.containsKey(_skipAuth)) {
            final access = await _tokenStore.readAccess();
            if (access != null) {
              options.headers['Authorization'] = 'Bearer $access';
            }
          }
          handler.next(options);
        },
        onResponse: (response, handler) async {
          if (response.statusCode != 401 ||
              response.requestOptions.extra.containsKey(_retried) ||
              response.requestOptions.extra.containsKey(_skipAuth)) {
            return handler.next(response);
          }

          // Another request may have renewed the session while this one was
          // in flight. If so, its 401 is about the old token: just resend.
          final sent = response.requestOptions.headers['Authorization'];
          final current = await _tokenStore.readAccess();
          if (current == null || sent == 'Bearer $current') {
            switch (await _refreshAccessToken()) {
              case _Refresh.renewed:
                break;
              case _Refresh.rejected:
                // Only the server saying so ends a session.
                await _tokenStore.clear();
                _sessionExpired.add(null);
                return handler.next(response);
              case _Refresh.unavailable:
                // Offline or a server fault: keep the session and let this
                // request fail, so the next one can try again.
                return handler.next(response);
            }
          }

          try {
            final retry = await _dio.fetch<dynamic>(
              response.requestOptions..extra[_retried] = true,
            );
            return handler.resolve(retry);
          } catch (_) {
            return handler.next(response);
          }
        },
      ),
    );
  }

  static const String _skipAuth = 'skipAuth';
  static const String _retried = 'retried';

  final Dio _dio;
  final TokenStore _tokenStore;
  final Logger _log = Logger('ApiClient');
  final StreamController<void> _sessionExpired = StreamController<void>.broadcast();

  /// Emits when the refresh token is dead and the user must sign in again.
  Stream<void> get onSessionExpired => _sessionExpired.stream;

  Future<void> dispose() => _sessionExpired.close();

  /// Options for endpoints that must not carry a bearer token — login,
  /// register and refresh itself.
  static Options get unauthenticated => Options(extra: {_skipAuth: true});

  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? query}) =>
      _dio.get<dynamic>(path, queryParameters: query);

  Future<Response<dynamic>> post(
    String path, {
    Object? data,
    Options? options,
  }) =>
      _dio.post<dynamic>(path, data: data, options: options);

  Future<Response<dynamic>> patch(String path, {Object? data}) =>
      _dio.patch<dynamic>(path, data: data);

  Future<_Refresh>? _refreshing;

  /// Refresh tokens work once, so requests that expire together must share
  /// one refresh. Separate ones would use a token the first had already
  /// replaced, and that failure would sign the user out.
  Future<_Refresh> _refreshAccessToken() =>
      _refreshing ??= _renew().whenComplete(() => _refreshing = null);

  Future<_Refresh> _renew() async {
    try {
      final refresh = await _tokenStore.readRefresh();
      if (refresh == null) return _Refresh.rejected;

      final response = await _dio.post<dynamic>(
        ApiContract.tokenRefresh,
        data: {ApiContract.refreshTokenKey: refresh},
        options: unauthenticated,
      );
      if (response.statusCode == 400 || response.statusCode == 401) {
        return _Refresh.rejected;
      }
      final body = response.data;
      if (response.statusCode != 200 || body is! Map) {
        return _Refresh.unavailable;
      }

      final access = body[ApiContract.accessTokenKey] as String?;
      if (access == null) return _Refresh.unavailable;

      // Rotate-on-refresh is enabled server-side, so a new refresh token may
      // come back with it; persist it or the next refresh uses a dead one.
      final rotated = body[ApiContract.refreshTokenKey] as String?;
      if (rotated != null) {
        await _tokenStore.save(access: access, refresh: rotated);
      } else {
        await _tokenStore.saveAccess(access);
      }
      return _Refresh.renewed;
    } catch (error) {
      _log.warning('Token refresh failed', error);
      return _Refresh.unavailable;
    }
  }
}

/// Pagination on top of [ApiClient.get], kept as an extension so it goes
/// through `get` (and so test doubles that stub `get` keep working).
extension ApiClientPages on ApiClient {
  /// Like [get], for a paginated DRF list: follows `next` until the last
  /// page (or [maxPages]) and returns one response whose `results` holds
  /// every row. Without this every list stopped at the first 20 rows.
  /// A non-200 on a later page keeps what was already read.
  Future<Response<dynamic>> getAllPages(
    String path, {
    Map<String, dynamic>? query,
    int maxPages = 10,
  }) async {
    final first = await get(path, query: query);
    if (first.statusCode != 200 || first.data is! Map || (first.data as Map)['results'] is! List) {
      return first;
    }
    final rows = [...((first.data as Map)['results'] as List)];
    var next = (first.data as Map)['next'];
    for (var page = 1; page < maxPages && next is String && next.isNotEmpty; page++) {
      // `next` is absolute and carries the server's own host, which can
      // differ from the base URL behind a proxy; keep only its path+query.
      final uri = Uri.parse(next);
      final response = await get(uri.path, query: uri.queryParameters);
      if (response.statusCode != 200 || response.data is! Map) break;
      final pageRows = (response.data as Map)['results'];
      if (pageRows is! List) break;
      rows.addAll(pageRows);
      next = (response.data as Map)['next'];
    }
    return Response<dynamic>(
      requestOptions: first.requestOptions,
      statusCode: first.statusCode,
      data: {...(first.data as Map), 'results': rows, 'next': null},
    );
  }
}
