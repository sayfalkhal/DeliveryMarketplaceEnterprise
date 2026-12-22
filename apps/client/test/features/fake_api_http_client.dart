import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef FakeApiResponse = ({int statusCode, Map<String, Object?> body});
typedef FakeApiHandler = FutureOr<FakeApiResponse> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String body,
);

/// In-memory HttpClient for widget tests running under Flutter's FakeAsync.
final class FakeApiHttpClient implements HttpClient {
  FakeApiHttpClient(this._handler);

  final FakeApiHandler _handler;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeRequest(method, url, _handler);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this.method, this.uri, this._handler);

  final FakeApiHandler _handler;
  final _headers = _FakeHeaders();
  final _body = StringBuffer();

  @override
  final String method;

  @override
  final Uri uri;

  @override
  HttpHeaders get headers => _headers;

  @override
  void write(Object? object) => _body.write(object);

  @override
  Future<HttpClientResponse> close() async {
    final response = await _handler(
      method,
      uri,
      _headers.values,
      _body.toString(),
    );
    return _FakeResponse(response.statusCode, jsonEncode(response.body));
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeHeaders implements HttpHeaders {
  final values = <String, String>{};
  ContentType? _contentType;

  @override
  ContentType? get contentType => _contentType;

  @override
  set contentType(ContentType? value) {
    _contentType = value;
    if (value != null) values[HttpHeaders.contentTypeHeader] = value.mimeType;
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name.toLowerCase()] = '$value';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeResponse(this.statusCode, String body) : _bytes = utf8.encode(body);

  final List<int> _bytes;

  @override
  final int statusCode;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(_bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
