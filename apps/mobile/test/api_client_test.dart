import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genie/core/api_client.dart';
import 'package:genie/core/secure_store.dart';

/// Answers every request with one canned HTTP response.
class _Canned implements HttpClientAdapter {
  _Canned(this.status, this.body, this.contentType);
  final int status;
  final String body;
  final String contentType;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async =>
      ResponseBody.fromString(body, status, headers: {
        Headers.contentTypeHeader: [contentType],
      });

  @override
  void close({bool force = false}) {}
}

Future<ApiException> _failure(int status, String body, {String contentType = 'text/plain'}) async {
  final dio = Dio()..httpClientAdapter = _Canned(status, body, contentType);
  final api = ApiClient(SecureStore(const FlutterSecureStorage()), dio: dio);
  try {
    await api.post<Map<String, dynamic>>('/v1/auth/register', body: const {}, auth: false);
  } on ApiException catch (e) {
    return e;
  }
  fail('expected an ApiException');
}

void main() {
  test('a 404 from somewhere other than the API reads as plain English', () async {
    final e = await _failure(404, 'The deployment could not be found on Vercel.');
    expect(e.statusCode, 404);
    expect(e.message, 'genie could not complete that (error 404). Please update the app and try again.');
  });

  test('other unexpected statuses never show the library text', () async {
    final e = await _failure(502, '<html>Bad gateway</html>', contentType: 'text/html');
    expect(e.message, 'Something went wrong (error 502). Please try again.');
  });

  test("the API's own error message is passed through", () async {
    final e = await _failure(409, '{"error":{"code":"conflict","message":"That username is taken."}}',
        contentType: 'application/json');
    expect(e.code, 'conflict');
    expect(e.message, 'That username is taken.');
  });
}
