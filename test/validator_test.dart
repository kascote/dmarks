import 'dart:async';

import 'package:dmarks/src/core/add.dart';
import 'package:dmarks/src/core/bookmarks.dart';
import 'package:dmarks/src/core/check.dart';
import 'package:dmarks/src/core/pool.dart';
import 'package:dmarks/src/core/validator.dart';
import 'package:dmarks/src/db/database.dart';
import 'package:dmarks/src/db/store.dart';
import 'package:dmarks/src/fetch/fetch.dart';
import 'package:model/model.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// What the fake network answers for each URL; unknown URLs time out.
typedef Answers = Map<String, PageFetch>;

PageFetch status(int code, {String title = '', List<(int, String)> hops = const []}) =>
    PageFetch(status: code, title: title, redirects: [for (final (s, to) in hops) (status: s, to: Uri.parse(to))]);

PageFetch fails(FetchError error) => PageFetch(error: error);

void main() {
  late Database db;
  late Bookmarks marks;
  late Answers answers;
  late List<String> fetched;

  Future<PageFetch> fetch(String url) async {
    fetched.add(url);
    await Future<void>.delayed(Duration.zero);
    return answers[url] ?? fails(FetchError.timeout);
  }

  setUp(() {
    db = openMemoryDatabase();
    var now = DateTime.utc(2026, 12, 7);
    marks = Bookmarks(Store(db, clock: () => now = now.add(const Duration(seconds: 1))));
    answers = {};
    fetched = [];
  });
  tearDown(() => db.close());

  Bookmark add(String url, {String title = '', List<String> tags = const []}) =>
      marks.add(NewBookmark(url: url, title: title, tags: tags));

  Future<ValidateSummary> validate(List<Bookmark> list, {bool apply = false, List<CheckReport>? reports}) =>
      Validator(marks, fetch).run(list, applyRedirects: apply, onCheck: reports?.add);

  group('recordCheck', () {
    LinkCheck outcome(CheckOutcome o, {int? status, String title = ''}) =>
        LinkCheck(outcome: o, status: status, title: title);

    test('ok fills an empty title only, and moves updated_at only then', () {
      final a = add('https://a.example/');
      final filled = marks.recordCheck(a.id, outcome(CheckOutcome.ok, status: 200, title: 'Page'));
      expect((filled.title, filled.checkStatus, filled.checkedAt != null), ('Page', 200, true));
      expect(filled.updatedAt.isAfter(a.updatedAt), isTrue);
      final again = marks.recordCheck(a.id, outcome(CheckOutcome.ok, status: 200, title: 'Other'));
      expect((again.title, again.updatedAt), ('Page', filled.updatedAt));
    });

    test('failing three times in a row makes it invalid; ok revives it', () {
      final a = add('https://a.example/');
      const fail = LinkCheck(outcome: CheckOutcome.failing, error: 'timed out');
      final once = marks.recordCheck(a.id, fail);
      expect((once.checkFailures, once.isInvalid, once.checkError), (1, false, 'timed out'));
      marks.recordCheck(a.id, fail);
      final third = marks.recordCheck(a.id, fail);
      expect((third.checkFailures, third.isInvalid), (3, true));
      final fourth = marks.recordCheck(a.id, fail);
      expect(fourth.invalidAt, third.invalidAt, reason: 'the first date is kept');
      final ok = marks.recordCheck(a.id, outcome(CheckOutcome.ok, status: 200));
      expect((ok.checkFailures, ok.isInvalid, ok.checkError), (0, false, null));
    });

    test('dead is invalid at once; unknown changes only the status', () {
      final a = add('https://a.example/');
      final dead = marks.recordCheck(a.id, outcome(CheckOutcome.dead, status: 404));
      expect((dead.isInvalid, dead.checkFailures), (true, 1));
      final unknown = marks.recordCheck(a.id, outcome(CheckOutcome.unknown, status: 403));
      expect((unknown.isInvalid, unknown.checkFailures, unknown.checkStatus), (true, 1, 403));
    });
  });

  group('moveUrl', () {
    test('to a free URL: the URL changes, the last check is forgotten', () {
      final a = add('http://a.example/');
      marks.recordCheck(a.id, const LinkCheck(outcome: CheckOutcome.dead, status: 404));
      final moved = marks.moveUrl(a.id, 'https://a.example');
      expect((moved.id, moved.url, moved.checkedAt, moved.isInvalid), (a.id, 'https://a.example/', null, false));
    });

    test('onto an existing bookmark: it gains tags and the earlier date; the moved one goes to the trash', () {
      final old = marks.add(NewBookmark(url: 'http://a.example/', tags: ['x', 'y'], createdAt: DateTime.utc(2010)));
      final target = add('https://a.example/', title: 'Kept', tags: ['y', 'z']);
      final survivor = marks.moveUrl(old.id, 'https://a.example/');
      expect(survivor.id, target.id);
      expect((survivor.title, survivor.createdAt), ('Kept', DateTime.utc(2010)));
      expect(survivor.tags, ['x', 'y', 'z']);
      final gone = marks.get(old.id);
      expect((gone.isDeleted, gone.url), (true, 'http://a.example/'));
    });

    test('onto a bookmark in the trash: refused, nothing changes', () {
      final a = add('http://a.example/');
      final trashed = add('https://a.example/');
      marks.delete(trashed.id);
      expect(
        () => marks.moveUrl(a.id, 'https://a.example/'),
        throwsA(isA<BookmarkExists>().having((e) => e.deleted, 'deleted', true)),
      );
      expect(marks.get(a.id).url, 'http://a.example/');
    });
  });

  group('toCheck', () {
    test('active ones, never checked first, then the oldest check; filters and limit', () {
      final a = add('https://a.example/', tags: ['t']);
      final b = add('https://b.example/', tags: ['t']);
      final c = add('https://c.example/');
      final d = add('https://d.example/', tags: ['t']);
      marks
        ..recordCheck(b.id, const LinkCheck(outcome: CheckOutcome.ok))
        ..recordCheck(a.id, const LinkCheck(outcome: CheckOutcome.dead))
        ..delete(d.id);
      List<String> urls(List<Bookmark> list) => [for (final x in list) x.url];
      expect(urls(marks.toCheck()), [c.url, b.url, a.url]);
      expect(urls(marks.toCheck(tags: ['T'])), [b.url, a.url]);
      expect(urls(marks.toCheck(invalidOnly: true)), [a.url]);
      expect(urls(marks.toCheck(limit: 1)), [c.url]);
      final bChecked = marks.get(b.id).checkedAt!;
      expect(urls(marks.toCheck(checkedBefore: bChecked.add(const Duration(milliseconds: 1)))), [c.url, b.url]);
    });
  });

  group('Validator', () {
    test('records each result and counts outcomes', () async {
      final ok = add('https://ok.example/');
      final dead = add('https://dead.example/');
      final down = add('https://down.example/');
      final shy = add('https://shy.example/');
      answers = {
        ok.url: status(200, title: 'OK page'),
        dead.url: status(404),
        down.url: status(503),
        shy.url: status(403),
      };
      final reports = <CheckReport>[];
      final s = await validate([ok, dead, down, shy], reports: reports);
      expect(s.networkDown, isFalse);
      expect([for (final o in CheckOutcome.values) s[o]], [1, 1, 1, 1]);
      expect((s.checked, s.nowInvalid), (4, 1));
      expect(reports, hasLength(4));
      expect(marks.get(ok.id).title, 'OK page');
      expect(marks.get(dead.id).isInvalid, isTrue);
      expect(marks.get(down.id).checkFailures, 1);
    });

    test('at most `width` at once, one per host', () async {
      final list = [for (var i = 0; i < 6; i++) add('https://h${i % 3}.example/$i')];
      var running = 0;
      var peak = 0;
      final hosts = <String>{};
      Future<PageFetch> slow(String url) async {
        final host = Uri.parse(url).host;
        expect(hosts.add(host), isTrue, reason: 'two requests to $host at once');
        peak = ++running > peak ? running : peak;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        running--;
        hosts.remove(host);
        return status(200);
      }

      final s = await Validator(marks, slow, width: 2).run(list);
      expect((s.checked, peak), (6, 2));
    });

    test('when the whole first batch cannot reach any host, nothing is recorded', () async {
      final list = [for (var i = 0; i < 20; i++) add('https://h$i.example/')];
      answers = {for (final b in list) b.url: fails(FetchError.dns)};
      final s = await validate(list);
      expect((s.networkDown, s.checked), (true, 0));
      expect(fetched.length, lessThan(20), reason: 'the run stops');
      expect(marks.toCheck().every((b) => b.checkedAt == null), isTrue);
    });

    test('one answer in the first batch is enough to go on', () async {
      final list = [for (var i = 0; i < 10; i++) add('https://h$i.example/')];
      answers = {for (final b in list.skip(1)) b.url: fails(FetchError.dns), list.first.url: status(200)};
      final s = await validate(list);
      expect((s.networkDown, s.checked), (false, 10));
    });

    test('a run of one or two is never judged network-down', () async {
      final a = add('https://gone.example/');
      final s = await validate([a]);
      expect((s.networkDown, s.checked, s[CheckOutcome.failing]), (false, 1, 1));
    });

    test('an http → https upgrade is applied; other redirects are suggested', () async {
      final a = add('http://a.example/');
      final b = add('https://b.example/');
      answers = {
        a.url: status(200, hops: [(301, 'https://a.example/')]),
        b.url: status(200, hops: [(301, 'https://b.example/new')]),
      };
      final s = await validate([a, b]);
      expect((s.moved, s.suggested), (1, 1));
      final upgraded = marks.get(a.id);
      expect((upgraded.url, upgraded.checkStatus), ('https://a.example/', 200));
      final suggested = marks.get(b.id);
      expect((suggested.url, suggested.redirectUrl), ('https://b.example/', 'https://b.example/new'));
    });

    test('--apply-redirects moves the bookmark, merging into one that has the URL', () async {
      final a = add('https://a.example/', tags: ['x']);
      final b = add('https://b.example/');
      final existing = add('https://new.example/b');
      answers = {
        a.url: status(200, hops: [(301, 'https://new.example/a')]),
        b.url: status(200, hops: [(308, 'https://new.example/b')]),
      };
      final reports = <CheckReport>[];
      final s = await validate([a, b], apply: true, reports: reports);
      expect((s.moved, s.merged, s.suggested), (2, 1, 0));
      final movedA = marks.get(a.id);
      expect((movedA.url, movedA.redirectUrl, movedA.checkStatus), ('https://new.example/a', null, 200));
      expect(marks.get(b.id).isDeleted, isTrue);
      expect(marks.get(existing.id).checkStatus, 200);
      expect(reports.singleWhere((r) => r.merged).after.id, existing.id);
    });

    test('a move onto a bookmark in the trash is refused, the suggestion stays', () async {
      final a = add('https://a.example/');
      final trashed = add('https://new.example/');
      marks.delete(trashed.id);
      answers = {
        a.url: status(200, hops: [(301, 'https://new.example/')]),
      };
      final s = await validate([a], apply: true);
      expect(s.refused.single.refused, 'https://new.example/');
      final kept = marks.get(a.id);
      expect((kept.url, kept.redirectUrl), ('https://a.example/', 'https://new.example/'));
    });
  });

  group('addBookmark', () {
    test('takes the title from the page and records the check', () async {
      answers = {'https://a.example/': status(200, title: 'From page')};
      final r = await addBookmark(marks, const NewBookmark(url: 'https://A.example'), fetch: fetch);
      expect((r.existed, r.bookmark.title, r.bookmark.checkStatus), (false, 'From page', 200));
      expect(r.bookmark.updatedAt, r.bookmark.createdAt);
    });

    test('a given title wins; a dead page is added, invalid', () async {
      answers = {'https://a.example/': status(404, title: 'Not found')};
      final r = await addBookmark(
        marks,
        const NewBookmark(url: 'https://a.example/', title: 'Mine'),
        fetch: fetch,
      );
      expect((r.bookmark.title, r.bookmark.isInvalid), ('Mine', true));
    });

    test('an existing URL is returned without fetching', () async {
      final a = add('https://a.example/');
      final r = await addBookmark(marks, const NewBookmark(url: 'https://a.example'), fetch: fetch);
      expect((r.existed, r.bookmark.id), (true, a.id));
      expect(fetched, isEmpty);
    });

    test('http that moves to https is added as https, or found there', () async {
      answers = {
        'http://a.example/': status(200, hops: [(301, 'https://a.example/')]),
        'http://b.example/': status(200, hops: [(301, 'https://b.example/')]),
      };
      final r = await addBookmark(marks, const NewBookmark(url: 'http://a.example'), fetch: fetch);
      expect(r.bookmark.url, 'https://a.example/');
      final b = add('https://b.example/');
      final found = await addBookmark(marks, const NewBookmark(url: 'http://b.example'), fetch: fetch);
      expect((found.existed, found.bookmark.id), (true, b.id));
    });

    test('without fetch, nothing reaches the network', () async {
      final r = await addBookmark(marks, const NewBookmark(url: 'https://a.example/'));
      expect((r.existed, r.bookmark.checkedAt), (false, null));
    });
  });

  group('runPool', () {
    test('a task that throws stops the rest and the error surfaces', () async {
      final started = <int>[];
      final run = runPool<int>(
        [1, 2, 3, 4],
        (i) async {
          started.add(i);
          if (i == 1) throw StateError('boom');
        },
        width: 1,
        key: (i) => i,
      );
      await expectLater(run, throwsStateError);
      expect(started, [1]);
    });

    test('an empty list completes', () async {
      await runPool<int>(const [], (_) async {}, width: 2, key: (i) => i);
    });
  });
}
