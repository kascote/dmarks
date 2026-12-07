import 'dart:async';

import 'package:model/model.dart';
import 'package:observe/observe.dart';

import 'api.dart';
import 'edit.dart';
import 'format.dart';

/// What the bookmarklet asks for, from the `/add` page URL:
/// `?url=<page>&title=<its title>&text=<selected text>&later=1`. Every
/// parameter is optional.
final class AddRequest {
  const new({this.url = '', this.title = '', this.text = '', this.later = false});

  /// Reads a page URL's query string ([search], with or without the `?`).
  factory parse(String search) {
    final params = Uri(query: search.startsWith('?') ? search.substring(1) : search).queryParameters;
    return AddRequest(
      url: params['url']?.trim() ?? '',
      title: params['title']?.trim() ?? '',
      text: params['text']?.trim() ?? '',
      later: params['later'] == '1',
    );
  }

  final String url;
  final String title;

  /// The text selected on the page, which becomes the description.
  final String text;

  /// Saved to read later: the read-later bookmarklet.
  final bool later;

  /// The form a new bookmark starts with.
  AddForm get form => (url: url, title: title, description: text, tags: const [], toRead: later, favorite: false);
}

/// The values of the add form.
typedef AddForm = ({String url, String title, String description, List<String> tags, bool toRead, bool favorite});

/// The form for [existing], adding what [form] brings without overriding
/// anything: title and description only where empty, the union of the
/// tags, and to-read or favorite when either side has it.
AddForm mergeForm(Bookmark existing, AddForm form) => (
  url: existing.url,
  title: existing.title.isEmpty ? form.title.trim() : existing.title,
  description: existing.description.isEmpty ? form.description.trim() : existing.description,
  tags: {...existing.tags, ...form.tags}.toList(),
  toRead: existing.toRead || form.toRead,
  favorite: existing.favorite || form.favorite,
);

enum AddPhase {
  /// Looking up whether the URL is saved already.
  loading,

  /// The form can be edited and saved.
  ready,
  saving,
  saved,
}

/// The `/add` page: a form to save one page, prefilled by the bookmarklet.
/// When the URL is bookmarked already, the page edits that bookmark
/// instead ([existing]); one in the trash is restored on save. No DOM here:
/// the view binds to these signals.
class AddState {
  new(this.api);

  final Api api;

  final Signal<AddPhase> phase = Signal(AddPhase.loading);

  /// The bookmark the URL already has, if any.
  final existing = Signal<Bookmark?>(null);

  /// Why the last lookup or save failed; `null` when it did not.
  final error = Signal<String?>(null);

  /// Every tag with its count, for autocomplete.
  final tags = Signal<List<Tag>>(const []);

  /// The heading: whether this adds a bookmark or edits one, or that it
  /// is done.
  late final ReadonlySignal<String> heading = computed(
    () => switch (existing.value) {
      _ when phase.value == AddPhase.saved => 'Saved',
      null => 'Add bookmark',
      final b when b.isDeleted => 'In the trash',
      _ => 'Already saved',
    },
  );

  /// A line under the heading about [existing]; empty for a new bookmark,
  /// and once saved.
  late final ReadonlySignal<String> note = computed(
    () => switch (existing.value) {
      _ when phase.value == AddPhase.saved => '',
      null => '',
      final b when b.isDeleted => 'Deleted on ${formatDate(b.deletedAt!)}. Saving restores it.',
      final b => 'Saved on ${formatDate(b.createdAt)}.',
    },
  );

  /// Looks up [request]'s URL and loads the tags. Completes with the
  /// values the form starts with: the request's, or the existing
  /// bookmark's with the request's merged in ([mergeForm]).
  Future<AddForm> start(AddRequest request) {
    unawaited(_loadTags());
    return _lookUp(request.form);
  }

  /// Saves [form]: adds a bookmark, or changes [existing]. Completes with
  /// `null` once [phase] is saved, or on a failure that [error] explains.
  ///
  /// When the URL turns out to have a bookmark already (saved meanwhile,
  /// or the URL was changed to one), [existing] becomes that bookmark and
  /// this completes with its form, [form] merged in, to show and save.
  Future<AddForm?> save(AddForm form) async {
    if (phase.peek() != AddPhase.ready) return null;
    batch(() {
      phase.value = AddPhase.saving;
      error.value = null;
    });
    try {
      await _save(form);
      phase.value = AddPhase.saved;
      return null;
    } on ApiException catch (e) {
      final other = e.error.existing;
      if (other != null) return await _switchTo(other.id, form);
      _fail(e.message);
    } on DmarksException catch (e) {
      _fail(e.message);
    }
    return null;
  }

  Future<void> _save(AddForm form) async {
    final b = existing.peek();
    if (b == null) {
      existing.value = await api.add(
        NewBookmark(
          url: form.url,
          title: form.title,
          description: form.description,
          tags: form.tags,
          toRead: form.toRead,
          favorite: form.favorite,
        ),
      );
      return;
    }
    final edit = Edit.between(
      b,
      url: form.url,
      title: form.title,
      description: form.description,
      tags: form.tags,
      toRead: form.toRead,
      favorite: form.favorite,
    );
    final live = b.isDeleted ? await api.restore(b.id) : b;
    existing.value = await edit.save(api, live.id) ?? live;
  }

  Future<AddForm?> _switchTo(BookmarkId id, AddForm form) async {
    try {
      final other = await api.bookmark(id);
      batch(() {
        existing.value = other;
        error.value = 'This URL is saved already; here it is with your changes. Save again to keep them.';
        phase.value = AddPhase.ready;
      });
      return mergeForm(other, form);
    } on ApiException catch (e) {
      _fail(e.message);
      return null;
    }
  }

  Future<AddForm> _lookUp(AddForm form) async {
    try {
      final found = await api.findByUrl(canonicalUrl(form.url));
      batch(() {
        existing.value = found;
        phase.value = AddPhase.ready;
      });
      return found == null ? form : mergeForm(found, form);
    } on DmarksException catch (e) {
      _fail(form.url.isEmpty ? null : e.message);
    } on ApiException catch (e) {
      _fail(e.message);
    }
    return form;
  }

  Future<void> _loadTags() async {
    try {
      tags.value = await api.tags();
    } on ApiException {
      return;
    }
  }

  void _fail(String? message) => batch(() {
    error.value = message;
    phase.value = AddPhase.ready;
  });
}
