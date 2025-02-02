import 'dart:convert';

import './import.dart';

/// Implements a parser for Mozilla Firefox bookmarks JSON format
///
/// To backup the bookmarks in Firefox, go to the Bookmarks Library (Ctrl+Shift+B),
/// click on the "Import and Backup" button, and select "Backup...".
class FirefoxParser {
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
      case final Map<String, dynamic> data:
        yield* _processNode(data, currentFolder: '');
      case _:
        throw JsonStructureException('Root JSON must be an object');
    }
  }

  /// Recursively processes a node in the JSON structure.
  ///
  /// Parameters:
  /// - [node]: The current JSON node being processed
  /// - [currentFolder]: The current folder path (used for nested folders)
  ///
  /// Yields:
  /// - [BookmarkEntry]: Records containing bookmark information
  ///
  /// Throws:
  /// - [JsonStructureException] if required fields are missing or have invalid types
  Iterable<BookmarkEntry> _processNode(Map<String, dynamic> node, {required String currentFolder}) sync* {
    try {
      switch (node) {
        // Container node (folder)
        case {
              'typeCode': final int typeCode,
              'title': final String title,
            }
            when typeCode == 2:
          final newFolder = currentFolder.isEmpty ? title : '$currentFolder/$title';

          // Process children if present
          switch (node['children']) {
            case final List<dynamic> children:
              for (final child in children) {
                switch (child) {
                  case final Map<String, dynamic> childNode:
                    yield* _processNode(childNode, currentFolder: newFolder);
                  case _:
                    throw JsonStructureException('Child node must be an object');
                }
              }
            case null: // No children is valid for empty folders
              break;
            case _:
              throw JsonStructureException('Children field must be an array when present');
          }

        // Leaf node (bookmark)
        case {
              'typeCode': final int typeCode,
              'title': final String title,
              'dateAdded': final int dateAdded,
              'uri': final String uri,
            }
            when typeCode == 1:
          if (_isValidUri(uri)) {
            yield (
              folder: currentFolder,
              title: title,
              dateAdded: dateAdded.toString(),
              uri: uri,
              description: '',
              toRead: '',
            );
          }

        // Invalid node structure
        case _:
          throw JsonStructureException(
            'Node is missing required fields or has invalid field types: $node',
          );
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
