import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'charset.dart';
import 'meta.dart';

/// How long one fetch may take in all: redirects, headers and body.
const fetchTimeout = Duration(seconds: 10);

/// How much of a page is read; a title is in the first few kilobytes.
const int maxBodyBytes = 1024 * 1024;

/// How many redirects a fetch follows before giving up.
const maxRedirects = 5;

/// A browser's User-Agent: some sites refuse or mangle anything else. This
/// is one person's tool, fetching a few pages at a time.
const userAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/131.0.0.0 Safari/537.36';

/// Fetches one page; what `add` and `validate` call. A function so tests can
/// replace the network.
typedef Fetch = Future<PageFetch> Function(String url);

/// Why a fetch got no HTTP response to classify.
enum FetchError {
  dns('DNS lookup failed'),
  refused('connection refused'),
  reset('connection reset'),
  tls('TLS error'),
  timeout('timed out'),
  network('network error'),
  tooManyRedirects('too many redirects'),
  badRedirect('redirect to a URL that is not http(s)');

  new(this.label);

  final String label;

  /// Whether the error is about reaching the host at all, as opposed to
  /// what the host answered.
  bool get isNetwork => index <= network.index;
}

/// One redirect followed: the status that sent it and where it pointed.
typedef Redirect = ({int status, Uri to});

/// What fetching a URL gave: the redirects followed, then either the final
/// [status] or an [error]. [title] and [description] come from a 2xx HTML
/// page, else are empty.
final class PageFetch {
  const new({
    this.redirects = const [],
    this.status,
    this.error,
    this.detail = '',
    this.title = '',
    this.description = '',
  }) : assert((status == null) != (error == null), 'either a status or an error');

  final List<Redirect> redirects;
  final int? status;
  final FetchError? error;

  /// More about [error], such as the OS message.
  final String detail;
  final String title;
  final String description;

  /// [error] and [detail] as one line, or `null` when there was a response.
  String? get errorMessage => switch (error) {
    null => null,
    final e when detail.isEmpty => e.label,
    final e => '${e.label}: $detail',
  };
}

/// Fetches pages with one `HttpClient`: `GET` only, redirects followed one
/// hop at a time so each one's status is known, at most [maxBodyBytes] of a
/// body read, and only `text/html` parsed.
final class PageFetcher {
  new({this.timeout = fetchTimeout})
    : _client = HttpClient()
        ..userAgent = userAgent
        ..connectionTimeout = timeout
        ..idleTimeout = const Duration(seconds: 2);

  final Duration timeout;
  final HttpClient _client;

  /// Never throws: every failure is a [PageFetch] with an error.
  Future<PageFetch> fetch(String url) async {
    final attempt = _Attempt();
    try {
      return await _follow(Uri.parse(url), attempt).timeout(timeout);
    } on TimeoutException {
      attempt.cancel();
      return PageFetch(redirects: attempt.redirects, error: FetchError.timeout);
    } on SocketException catch (e) {
      return _failed(attempt, _socketError(e), e.osError?.message ?? e.message);
    } on TlsException catch (e) {
      return _failed(attempt, FetchError.tls, e.osError?.message ?? e.message);
    } on HttpException catch (e) {
      return _failed(attempt, FetchError.reset, e.message);
    }
  }

  /// Closes the connections kept alive between fetches.
  void close() => _client.close(force: true);

  Future<PageFetch> _follow(Uri start, _Attempt attempt) async {
    var uri = start;
    while (true) {
      final response = await _get(uri, attempt);
      final status = response.statusCode;
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (!_redirects.contains(status) || location == null) return await _page(response, attempt);
      await _discard(response);
      if (attempt.redirects.length == maxRedirects) return _failed(attempt, FetchError.tooManyRedirects, '');
      final next = uri.resolve(location);
      attempt.redirects.add((status: status, to: next));
      if (next.scheme != 'http' && next.scheme != 'https') return _failed(attempt, FetchError.badRedirect, '$next');
      uri = next;
    }
  }

  Future<HttpClientResponse> _get(Uri uri, _Attempt attempt) async {
    final request = attempt.track(await _client.getUrl(uri))
      ..followRedirects = false
      ..headers.set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml;q=0.9,*/*;q=0.8')
      ..headers.set(HttpHeaders.acceptLanguageHeader, 'en');
    return await request.close();
  }

  Future<PageFetch> _page(HttpClientResponse response, _Attempt attempt) async {
    final status = response.statusCode;
    final type = response.headers.contentType;
    if (status < 200 || status > 299 || !_isHtml(type)) {
      await _discard(response);
      return PageFetch(redirects: attempt.redirects, status: status);
    }
    final meta = pageMeta(decodeHtml(await _read(response), declared: type?.charset));
    return PageFetch(redirects: attempt.redirects, status: status, title: meta.title, description: meta.description);
  }

  static const _redirects = {301, 302, 303, 307, 308};

  /// No `Content-Type` at all is given the benefit of the doubt.
  static bool _isHtml(ContentType? type) =>
      type == null || type.mimeType == 'text/html' || type.mimeType == 'application/xhtml+xml';

  /// The first [maxBodyBytes] of the body; the connection is dropped there.
  static Future<Uint8List> _read(Stream<List<int>> body) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in body) {
      bytes.add(chunk);
      if (bytes.length >= maxBodyBytes) break;
    }
    final all = bytes.takeBytes();
    return all.length > maxBodyBytes ? Uint8List.sublistView(all, 0, maxBodyBytes) : all;
  }

  /// Drops a body without reading it.
  static Future<void> _discard(HttpClientResponse response) => response.listen(null).cancel();

  static PageFetch _failed(_Attempt attempt, FetchError error, String detail) =>
      PageFetch(redirects: attempt.redirects, error: error, detail: detail);

  static FetchError _socketError(SocketException e) {
    final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    if (text.contains('host lookup') || text.contains('nodename nor servname') || text.contains('not known')) {
      return FetchError.dns;
    }
    if (text.contains('refused')) return FetchError.refused;
    if (text.contains('reset') || text.contains('closed')) return FetchError.reset;
    return FetchError.network;
  }
}

/// One fetch in flight: its redirects so far, and its current request, so
/// a timeout can abort it.
final class _Attempt {
  final List<Redirect> redirects = [];
  HttpClientRequest? _request;
  bool _cancelled = false;

  /// Registers [request] as the current one; aborts it at once when the
  /// fetch has already timed out (it was still connecting).
  HttpClientRequest track(HttpClientRequest request) {
    _request = request;
    if (_cancelled) request.abort();
    return request;
  }

  void cancel() {
    _cancelled = true;
    _request?.abort();
  }
}
