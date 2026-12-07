import 'package:model/model.dart';

import '../fetch/fetch.dart';

/// What a check says about a link.
enum CheckOutcome {
  /// A 2xx answer: the link works.
  ok,

  /// 404 or 410: the page is gone; the link is invalid at once.
  dead,

  /// No answer (DNS, connection, TLS, timeout, a redirect loop) or a 5xx:
  /// maybe temporary, so the link is invalid only after
  /// [LinkCheck.failuresToInvalid] in a row.
  failing,

  /// Any other answer, such as 401, 403 or 429 from bot protection: says
  /// nothing about the link, so only the status is recorded.
  unknown,
}

/// A fetch, judged: what to record about a bookmark.
final class LinkCheck {
  const new({
    required this.outcome,
    this.status,
    this.error,
    this.upgrade,
    this.redirect,
    this.title = '',
    this.description = '',
    this.isNetworkFailure = false,
  });

  /// A fetch of [url], judged.
  ///
  /// Redirects: an `http` → `https` move to the same address, as the first
  /// hop, is an [upgrade], applied without asking whatever its status. After
  /// it, a chain of permanent redirects (301, 308) only, ending in a 2xx, is
  /// a [redirect] suggestion; a temporary one anywhere (302, 303, 307) means
  /// no suggestion. The page's title and description are kept only from a
  /// 2xx answer.
  factory of(String url, PageFetch fetch) {
    final outcome = _outcome(fetch);
    if (outcome != CheckOutcome.ok) {
      return LinkCheck(
        outcome: outcome,
        status: fetch.status,
        error: fetch.errorMessage,
        isNetworkFailure: fetch.error?.isNetwork ?? false,
      );
    }
    final upgrade = _upgrade(url, fetch.redirects);
    return LinkCheck(
      outcome: outcome,
      status: fetch.status,
      upgrade: upgrade,
      redirect: _suggestion(upgrade ?? url, fetch.redirects.skip(upgrade == null ? 0 : 1).toList()),
      title: fetch.title,
      description: fetch.description,
    );
  }

  /// How many [CheckOutcome.failing] checks in a row make a link invalid.
  static const failuresToInvalid = 3;

  final CheckOutcome outcome;

  /// The final HTTP status, when there was one.
  final int? status;

  /// Why there was no HTTP status.
  final String? error;

  /// The `https` form of an `http` URL, canonical, to switch to.
  final String? upgrade;

  /// Where the URL (after [upgrade]) permanently redirects, canonical.
  final String? redirect;
  final String title;
  final String description;

  /// The count of failed checks in a row once this one is recorded after
  /// [previous] of them.
  int failuresAfter(int previous) => switch (outcome) {
    CheckOutcome.ok => 0,
    CheckOutcome.dead || CheckOutcome.failing => previous + 1,
    CheckOutcome.unknown => previous,
  };

  /// Whether the link is invalid once this check is recorded after
  /// [previous] failures in a row: `true` or `false`, or `null` when this
  /// check does not change it.
  bool? invalidAfter(int previous) => switch (outcome) {
    CheckOutcome.ok => false,
    CheckOutcome.dead => true,
    CheckOutcome.failing when failuresAfter(previous) >= failuresToInvalid => true,
    CheckOutcome.failing || CheckOutcome.unknown => null,
  };

  /// This check without its redirect suggestion: what to record once the
  /// bookmark has moved to the redirect's target.
  LinkCheck get applied => LinkCheck(
    outcome: outcome,
    status: status,
    error: error,
    title: title,
    description: description,
    isNetworkFailure: isNetworkFailure,
  );

  /// Whether the check failed before any HTTP answer (DNS, connection, TLS,
  /// timeout): what a run sees everywhere when the network is down.
  final bool isNetworkFailure;
}

CheckOutcome _outcome(PageFetch fetch) => switch (fetch.status) {
  null => CheckOutcome.failing,
  >= 200 && < 300 => CheckOutcome.ok,
  404 || 410 => CheckOutcome.dead,
  >= 500 => CheckOutcome.failing,
  _ => CheckOutcome.unknown,
};

/// The canonical `https` URL when the first redirect only switches [url]
/// from `http` to `https`.
String? _upgrade(String url, List<Redirect> redirects) {
  if (redirects.isEmpty || !url.startsWith('http:')) return null;
  final https = _canonical(Uri.parse(url).replace(scheme: 'https'));
  return https != null && https == _canonical(redirects.first.to) ? https : null;
}

/// The canonical final target of [redirects] when every one is permanent
/// and it is not [url] itself.
String? _suggestion(String url, List<Redirect> redirects) {
  if (redirects.isEmpty || !redirects.every((r) => r.status == 301 || r.status == 308)) return null;
  final target = _canonical(redirects.last.to);
  return target == url ? null : target;
}

String? _canonical(Uri uri) {
  try {
    return canonicalUrl(uri.toString());
  } on DmarksException {
    return null;
  }
}
