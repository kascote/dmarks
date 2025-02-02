import 'package:html/dom.dart';
import 'package:html/parser.dart' as parser;
import 'package:http/http.dart' as http;

/// Custom exception for handling HTTP errors when fetching webpage metadata.
///
/// Wraps both 4xx and 5xx HTTP errors with specific error codes and messages.
class WebpageMetadataException implements Exception {
  /// The HTTP status code of the error.
  final int statusCode;

  /// A descriptive message about the error.
  final String message;

  /// Creates a new [WebpageMetadataException].
  ///
  /// [statusCode] must be a valid HTTP status code (400-599).
  /// [message] provides additional context about the error.
  const WebpageMetadataException({
    required this.statusCode,
    required this.message,
  }) : assert(statusCode >= 400 && statusCode < 600, 'Invalid HTTP status code: $statusCode');

  @override
  String toString() => 'WebpageMetadataException: $message (Status Code: $statusCode)';
}

/// Represents the metadata extracted from a webpage.
typedef WebpageMetadata = ({Uri url, Uri? finalUrl, String title, String description, String keywords});

/// Fetches and extracts metadata from a specified URL.
///
/// Returns a [WebpageMetadata] record containing the page's title, description,
/// and keywords. If any metadata is not found, returns an empty string for that field.
///
/// Parameters:
/// - [uri]: The URL to fetch metadata from.
/// - [maxRedirects]: Maximum number of redirects to follow (defaults to 5).
/// - [userAgent]: Custom user agent string for the request (defaults to 'Dart/3.0').
///
/// Throws:
/// - [WebpageMetadataException] for HTTP 4xx and 5xx errors
/// - [ArgumentError] if the URL is invalid
/// - [FormatException] if the response cannot be parsed as HTML
Future<WebpageMetadata> fetchWebpage({
  required Uri uri,
  int maxRedirects = 5,
  int timeoutSeconds = 30,
  String userAgent = 'Dart/3.0',
}) async {
  final client = http.Client();
  try {
    final response = await client.get(
      uri,
      headers: {
        'User-Agent': userAgent,
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.8,ko;q=0.5,es-AR;q=0.3',
        'Connection': 'keep-alive',
        'Upgrade-Insecure-Requests': '1',
        'Sec-Fetch-Dest': 'document',
        'Sec-Fetch-Mode': 'navigate',
        'Sec-Fetch-Site': 'none',
        'Sec-Fetch-User': '?1',
      },
    ).timeout(
      Duration(seconds: timeoutSeconds),
      onTimeout: () => throw WebpageMetadataException(
        statusCode: 408,
        message: 'Request timeout while fetching $uri',
      ),
    );

    Uri? finalUri;
    if (response case http.BaseResponseWithUrl(:final url)) {
      finalUri = url;
    }

    // Handle HTTP errors
    if (response.statusCode >= 400) {
      throw WebpageMetadataException(
        statusCode: response.statusCode,
        message: 'Failed to fetch $uri',
      );
    }

    // Parse HTML content
    final document = parser.parse(response.body);

    return (
      url: uri,
      finalUrl: finalUri,
      title: _extractTitle(document),
      description: _extractMetaContent(document, 'description'),
      keywords: _extractMetaContent(document, 'keywords'),
    );
  } finally {
    client.close();
  }
}

/// Extracts the title from the HTML document.
///
/// Returns an empty string if no title is found.
String _extractTitle(Document document) {
  final titleElement = document.querySelector('title');
  return titleElement?.text.trim() ?? '';
}

/// Extracts content from a meta tag with the specified name.
///
/// Returns an empty string if the meta tag is not found.
String _extractMetaContent(Document document, String name) {
  final metaElement = document.querySelector('meta[name="$name"]');
  return metaElement?.attributes['content']?.trim() ?? '';
}
