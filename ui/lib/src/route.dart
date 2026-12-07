import 'package:model/model.dart';

/// The page's views. Each but [tags] and [bookmarklet] is a list of
/// bookmarks ([listsBookmarks]); [param] is its name in the page URL
/// (`?view=`).
enum View {
  all('', 'All'),
  toRead('toread', 'To read'),
  favorites('favorites', 'Favorites'),
  invalid('invalid', 'Invalid'),
  trash('trash', 'Trash'),
  tags('tags', 'Tags'),
  bookmarklet('bookmarklet', 'Bookmarklet');

  new(this.param, this.label);

  final String param;
  final String label;

  bool get listsBookmarks => this != tags && this != bookmarklet;

  static View parse(String? param) => values.firstWhere((v) => v.param == (param ?? ''), orElse: () => all);

  /// How many bookmarks the view holds, per [stats]; `null` for a view
  /// that is not a list.
  int? count(Stats stats) => switch (this) {
    all => stats.active,
    toRead => stats.toRead,
    favorites => stats.favorites,
    invalid => stats.invalid,
    trash => stats.trash,
    tags || bookmarklet => null,
  };
}

/// What the page shows, all of it in its URL: `?q=<search>&tag=<tag>&view=<view>`.
/// Default values are left out of the URL.
final class Route {
  const new({this.text = '', this.tag, this.view = View.all});

  /// Reads a page URL's query string ([search], with or without the `?`).
  /// Unknown parameters and an unknown view are ignored.
  factory parse(String search) {
    final params = Uri(query: search.startsWith('?') ? search.substring(1) : search).queryParameters;
    final tag = params['tag']?.trim() ?? '';
    return Route(text: params['q'] ?? '', tag: tag.isEmpty ? null : tag, view: View.parse(params['view']));
  }

  /// The search box's text.
  final String text;

  /// The tag the list is narrowed to, if any.
  final String? tag;
  final View view;

  /// `?q=…&tag=…&view=…`, or an empty string for the default route.
  String toSearch() {
    final params = {if (text.isNotEmpty) 'q': text, 'tag': ?tag, if (view != View.all) 'view': view.param};
    return params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
  }

  Route copyWith({String? text, String? Function()? tag, View? view}) =>
      Route(text: text ?? this.text, tag: tag == null ? this.tag : tag(), view: view ?? this.view);

  /// The bookmarks this route lists, one page of [limit] from [offset].
  BookmarkQuery query({int limit = BookmarkQuery.defaultLimit, int offset = 0}) => BookmarkQuery(
    text: text,
    tags: [?tag],
    state: view == View.trash ? BookmarkState.deleted : BookmarkState.active,
    toRead: view == View.toRead ? true : null,
    favorite: view == View.favorites ? true : null,
    invalid: view == View.invalid ? true : null,
    sort: view == View.trash
        ? BookmarkSort.updated
        : text.trim().isEmpty
        ? BookmarkSort.created
        : BookmarkSort.relevance,
    limit: limit,
    offset: offset,
  );

  @override
  String toString() => 'Route(${toSearch()})';
}
