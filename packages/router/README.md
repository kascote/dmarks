# router

Small signal-driven client-side router over `window.history`, `observe`
signals and `domkit` event delegation.

```dart
import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:router/router.dart';
import 'package:web/web.dart';

enum Page { home, profile, user, files }

final router = Router<Page>([
  const Route('/', Page.home),
  const Route('/users/:id', Page.user),
  const Route('/users/profile', Page.profile),
  const Route('/files/*path', Page.files),
]);

final scope = Disposer()
  ..add(router.start())
  ..add(router.bindLinks(document.body!))
  ..add(effect(() {
    final match = router.match.value;
    if (match == null) {
      renderNotFound(router.location.value.path);
      return;
    }
    switch (match.data) {
      case Page.home: renderHome();
      case Page.profile: renderProfile();
      case Page.user: renderUser(match.params['id']!);
      case Page.files: renderFiles(match.params['path']!);
    }
  }));
```

Notes:

- **Precedence by specificity, not registration order:** at each segment,
  static literals beat `:param`, which beats trailing `*` / `*name`
  wildcards. `/users/profile` always beats `/users/:id`, and backtracking
  handles overlapping subtrees (`/users/profile/settings` +
  `/users/:id/edit` matches `/users/profile/edit` with `id = 'profile'`).
- **Fail-fast conflicts:** ambiguous routes (`/users/:id` and
  `/users/:name`, or `/files/*` and `/files/*rest`) throw an `ArgumentError`
  when the matcher is built. Sibling subtrees may use different param names
  (`/users/:id/posts` and `/users/:userId/settings`).
- **Encoding and normalization:** trailing slashes are normalized (`/`
  excepted), static segments are matched literally (no regex pitfalls), and
  captured params are percent-decoded per segment so encoded slashes stay
  intact (`/tags/c%2Fd` → `c/d`).
- **Grouping:** `Route.group('/admin', [...], before: guard)` prefixes
  routes (nestable) and runs the group guard before each route's guard.
- **Guards:** `router.before(...)` and per-route `before:` return `Allow()`,
  `Cancel()`, or `Redirect('/login')`. On `popstate`, a `Cancel()` restores
  the previous URL. Every registration returns a `Dispose`.
- **Links:** `bindLinks(root)` uses one `domkit` delegated click listener
  (default selector `[data-route]`), so dynamically rendered elements work
  automatically. Modified clicks (`Cmd`/`Ctrl`/`Shift`/middle-click),
  `target="_blank"`, `download`, cross-origin URLs, and paths outside `base`
  are left to the browser. Add `data-replace` for `replaceState`.
- **Pure Dart matcher:** `package:router/matcher.dart` exports
  `RouteMatcher`, `Route`, `RouteLocation`, `RouteMatch`, `buildPath` and
  `buildUrl` with no `package:web` or `observe` dependency.

Deliberately does not: support async guards, nested route outlets, view
mounting, or hash-only routing.

- Platform: pure Dart for `matcher.dart` (VM and web); browser (`web`,
  `observe`, `domkit`) for `router.dart`.
- Tests: `dart test -p vm` and `dart test -p chrome`
