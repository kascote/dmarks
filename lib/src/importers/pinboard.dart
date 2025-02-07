import 'dart:convert';

import './import.dart';

/// Implements a parser for Pinboard bookmarks JSON format
class PinboardParser {
  /// Parses a JSON string and yields BookmarkEntry records for each valid bookmark.
  ///
  /// Parameters:
  /// - [jsonString]: The JSON content to be parsed.
  ///
  /// Yields:
  /// - [BookmarkEntry]: Records containing bookmark information
  ///
  /// Throws:
  /// - [FormatException] if the JSON is invalid
  /// - [JsonStructureException] if the JSON structure is invalid
  Iterable<BookmarkEntry> parseJson(String jsonString) sync* {
    final dynamic jsonData = json.decode(jsonString);

    switch (jsonData) {
      case final List<dynamic> data:
        yield* _processNode(data);
      case _:
        throw JsonStructureException('Root JSON must be an array');
    }
  }

  /// Recursively processes a node in the JSON structure.
  ///
  /// Parameters:
  /// - [nodeList]: The current JSON node being processed
  ///
  /// Yields:
  /// - [BookmarkEntry]: Records containing bookmark information
  ///
  /// Throws:
  /// - [JsonStructureException] if required fields are missing or have invalid types
  Iterable<BookmarkEntry> _processNode(List<dynamic> nodeList) sync* {
    try {
      for (final node in nodeList) {
        switch (node) {
          case {
              'href': final String url,
              'description': final String title,
              'extended': final String description,
              'time': final String dateAdded,
              'tags': final String tags,
              'toread': final String toRead,
            }:
            if (_isValidUri(url)) {
              yield (
                folder: tags,
                title: title,
                description: description,
                dateAdded: dateAdded,
                uri: url,
                toRead: toRead,
              );
            }

          // Invalid node structure
          case _:
            throw JsonStructureException(
              'Node is missing required fields or has invalid field types: $node',
            );
        }
      }
    } catch (e) {
      if (e is JsonStructureException) {
        rethrow;
      }
      throw JsonStructureException('Error processing node: $e');
    }
  }

  /// Validates if a URI is an http/s schema
  ///
  /// Parameters:
  /// - [uri]: The URI to validate
  ///
  /// Returns:
  /// - [bool]: True if the URI starts with http:// or https://
  bool _isValidUri(String uri) {
    return uri.startsWith('http://') || uri.startsWith('https://');
  }
}
