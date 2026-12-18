import 'dart:convert';
import 'dart:typed_data';

import 'package:carelite_app/core/network/api/api_client.dart';
import 'package:carelite_app/core/network/api/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryTokens implements TokenStore {
  String? access = 'old';
  String? refresh = 'r1';

  @override
  Future<String?> readAccess() async => access;
  @override
  Future<String?> readRefresh() async => refresh;
  @override
  Future<void> save({required String access, required String refresh}) async {
    this.access = access;
    this.refresh = refresh;
  }

  @override
  Future<void> saveAccess(String access) async => this.access = access;
  @override
  Future<void> clear() async => access = refresh = null;
  @override
  Future<bool> get hasSession async => refresh != null;
}

/// Behaves like the server: access token 'old' has expired, and each
/// refresh token works once.
class _Server implements HttpClientAdapter {
  int refreshes = 0;
  String validRefresh = 'r1';

  /// What a refresh answers instead of working, or 0 for a lost connection.
  int? refreshFailure;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async {
    if (options.path.contains('refresh')) {
      refreshes++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (refreshFailure == 0) {
        throw DioException.connectionError(requestOptions: options, reason: 'offline');
      }
      if (refreshFailure case final status?) return _json(status, {});
      if ((options.data as Map)['refresh'] != validRefresh) return _json(401, {});
      validRefresh = 'r2';
      return _json(200, {'access': 'new', 'refresh': 'r2'});
    }
    final authorization = options.headers['Authorization'];
    // Answers after the others have already renewed the session.
    if (options.path == '/slow' && authorization == 'Bearer old') {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    return authorization == 'Bearer new' ? _json(200, {'ok': true}) : _json(401, {});
  }

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

void main() {
  late _MemoryTokens tokens;
  late _Server server;
  late ApiClient client;
  late int signOuts;

  setUp(() {
    tokens = _MemoryTokens();
    server = _Server();
    signOuts = 0;
    client = ApiClient(tokenStore: tokens, dio: Dio()..httpClientAdapter = server);
    client.onSessionExpired.listen((_) => signOuts++);
  });

  test('requests that expire together share one refresh and stay signed in', () async {
    final responses = await Future.wait([for (var i = 0; i < 5; i++) client.get('/$i')]);
    expect(responses.map((r) => r.statusCode), everyElement(200));
    expect(server.refreshes, 1);
    expect(tokens.refresh, 'r2');
    expect(signOuts, 0);
  });

  test('a 401 that arrives after the refresh resends without refreshing again', () async {
    final responses = await Future.wait([client.get('/quick'), client.get('/slow')]);
    expect(responses.map((r) => r.statusCode), everyElement(200));
    expect(server.refreshes, 1);
    expect(signOuts, 0);
  });

  for (final failure in [0, 503]) {
    test('a refresh that fails with ${failure == 0 ? 'no connection' : failure} keeps the session', () async {
      server.refreshFailure = failure;
      expect((await client.get('/x')).statusCode, 401);
      expect(tokens.refresh, 'r1');
      await Future<void>.delayed(Duration.zero);
      expect(signOuts, 0);

      server.refreshFailure = null;
      expect((await client.get('/x')).statusCode, 200);
    });
  }

  test('a refresh the server rejects signs the user out', () async {
    server.validRefresh = 'something else';
    expect((await client.get('/x')).statusCode, 401);
    await Future<void>.delayed(Duration.zero);
    expect(tokens.refresh, isNull);
    expect(signOuts, 1);
  });
}
