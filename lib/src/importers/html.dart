import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import './import.dart';

/// Implements a parser for bookmarks in HTML format
///
class HtmlParser {
  /// Parses an HTML string and yields BookmarkEntry records for each valid bookmark.
  ///
  /// Parameters:
  /// - [htmlString]: The HTML content to be parsed.
  ///
  /// Yields:
  /// - [BookmarkEntry]: Records containing bookmark information
  ///
  /// Throws:
  /// - [FormatException] if the HTML is invalid
  Iterable<BookmarkEntry> parseHtml(String htmlString) sync* {
    final document = html_parser.parse(htmlString);
    final root = document.querySelector('dl');

    if (root == null) {
      throw JsonStructureException('Root HTML must contain a <dl> element');
    }

    yield* _processNode(root, currentFolder: '');
  }

  /// Recursively processes a node in the HTML structure.
  ///
  /// Parameters:
  /// - [node]: The current HTML node being processed
  /// - [currentFolder]: The current folder path (used for nested folders)
  ///
  /// Yields:
  /// - [BookmarkEntry]: Records containing bookmark information
  ///
  /// Throws:
  /// - [JsonStructureException] if required fields are missing or have invalid types
  Iterable<BookmarkEntry> _processNode(Element node, {required String currentFolder}) sync* {
    try {
      for (final child in node.children) {
        switch (child.localName?.toLowerCase()) {
          case 'dt':
            // Process DT element which can contain either an A tag (bookmark) or H3 tag (folder)
            for (final dtChild in child.children) {
              switch (dtChild.localName?.toLowerCase()) {
                case 'a':
                  // This is a bookmark
                  final uri = dtChild.attributes['href'];
                  final title = dtChild.text;
                  final dateAdded = dtChild.attributes['add_date'];

                  if (uri != null && _isValidUri(uri)) {
                    yield (
                      folder: currentFolder,
                      title: title,
                      dateAdded: dateAdded ?? '',
                      uri: uri,
                      description: '',
                      toRead: '',
                    );
                  }

                case 'h3':
                  // This is a folder
                  final folderName = dtChild.text;
                  final newFolder = currentFolder.isEmpty ? folderName : '$currentFolder/$folderName';

                  // Look for the next DL element which contains folder contents
                  final dlElement = child.getElementsByTagName('dl').firstOrNull;
                  if (dlElement != null) {
                    yield* _processNode(dlElement, currentFolder: newFolder);
                  }

                case _:
                  // Ignore other elements
                  continue;
              }
            }

          case _:
            // Ignore other elements
            continue;
        }
      }
    } catch (e) {
      if (e is JsonStructureException) {
        rethrow;
      }
      throw JsonStructureException('Error processing HTML node: $e');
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
