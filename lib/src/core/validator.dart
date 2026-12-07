import 'dart:math';

import 'package:model/model.dart';

import '../fetch/fetch.dart';
import 'bookmarks.dart';
import 'check.dart';
import 'pool.dart';

/// A bookmark is due for a check when its last one is older than this.
const checkInterval = Duration(days: 30);

/// How many bookmarks a run checks at most, unless told otherwise.
const defaultCheckLimit = 200;

/// How many checks run at once (one per host at most).
const checkWidth = 8;

/// One bookmark checked: as it was [before], the [check], and the bookmark
/// [after] recording it, which is another one when the URL moved onto a
/// bookmark that already had it.
final class CheckReport {
  const new(this.before, this.check, this.after, {this.refused});

  final Bookmark before;
  final LinkCheck check;
  final Bookmark after;

  /// A URL the bookmark could not move to: another bookmark has it, in the
  /// trash.
  final String? refused;

  bool get moved => after.url != before.url;

  /// Whether the bookmark moved onto another one, and went to the trash.
  bool get merged => after.id != before.id;

  bool get nowInvalid => !before.isInvalid && after.isInvalid;

  bool get revived => before.isInvalid && !after.isInvalid;
}

/// What a run did, in counts.
final class ValidateSummary {
  final Map<CheckOutcome, int> _outcomes = {};

  /// Every check of the first batch failed before reaching any host: the
  /// run stopped and recorded nothing.
  bool networkDown = false;
  int nowInvalid = 0;
  int revived = 0;
  int suggested = 0;
  int moved = 0;
  int merged = 0;
  final List<CheckReport> refused = [];

  int operator [](CheckOutcome outcome) => _outcomes[outcome] ?? 0;

  int get checked => _outcomes.values.fold(0, (a, b) => a + b);

  void _add(CheckReport report) {
    _outcomes.update(report.check.outcome, (n) => n + 1, ifAbsent: () => 1);
    if (report.nowInvalid) nowInvalid++;
    if (report.revived) revived++;
    if (report.after.redirectUrl != null && report.check.redirect != null) suggested++;
    if (report.moved) moved++;
    if (report.merged) merged++;
    if (report.refused != null) refused.add(report);
  }
}

/// Checks bookmarks' links and records what it finds: [checkWidth] at once,
/// one per host.
final class Validator {
  new(this._marks, this._fetch, {this.width = checkWidth});

  final Bookmarks _marks;
  final Fetch _fetch;
  final int width;

  /// The smallest run the network-down rule applies to: a run of one or two
  /// whose hosts do not resolve is about those hosts, not the network.
  static const minProbe = 3;

  /// Checks [bookmarks] and records each result as it comes, calling
  /// [onCheck] after each.
  ///
  /// An `http` → `https` upgrade is always applied; with [applyRedirects],
  /// a permanent redirect is applied too instead of only suggested. A
  /// bookmark that moves to a URL another one has merges into it.
  ///
  /// When every check of the first batch (the first [width] to finish)
  /// fails before reaching its host, the network looks down: the run stops,
  /// records nothing, and the summary says [ValidateSummary.networkDown].
  Future<ValidateSummary> run(
    List<Bookmark> bookmarks, {
    bool applyRedirects = false,
    void Function(CheckReport report)? onCheck,
  }) async {
    final summary = ValidateSummary();
    final probe = bookmarks.length < minProbe ? 0 : min(width, bookmarks.length);
    final held = <(Bookmark, LinkCheck)>[];

    void record(Bookmark bookmark, LinkCheck check) {
      final report = _record(bookmark, check, applyRedirects: applyRedirects);
      summary._add(report);
      onCheck?.call(report);
    }

    Future<void> check(Bookmark bookmark) async {
      final result = LinkCheck.of(bookmark.url, await _fetch(bookmark.url));
      if (summary.networkDown) return;
      if (held.length == probe) return record(bookmark, result);
      held.add((bookmark, result));
      if (held.length < probe) return;
      if (held.every((h) => h.$2.isNetworkFailure)) {
        summary.networkDown = true;
        return;
      }
      for (final (b, c) in held) {
        record(b, c);
      }
    }

    await runPool(bookmarks, check, width: width, key: (b) => Uri.parse(b.url).host, stop: () => summary.networkDown);
    return summary;
  }

  /// Applies the move the check calls for, if any, then records the check
  /// on the bookmark that has the URL now, in one transaction.
  CheckReport _record(Bookmark bookmark, LinkCheck check, {required bool applyRedirects}) => _marks.transaction(() {
    final targets = [
      if (applyRedirects && check.redirect != null) check.redirect!,
      if (check.upgrade != null) check.upgrade!,
    ];
    var id = bookmark.id;
    var url = bookmark.url;
    String? refused;
    for (final target in targets) {
      try {
        final moved = _marks.moveUrl(bookmark.id, target);
        (id, url) = (moved.id, moved.url);
        break;
      } on BookmarkExists {
        refused ??= target;
      }
    }
    final after = _marks.recordCheck(id, url == check.redirect ? check.applied : check);
    return CheckReport(bookmark, check, after, refused: refused);
  });
}
