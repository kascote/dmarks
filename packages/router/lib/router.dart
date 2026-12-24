/// Small signal-driven client-side router over `window.history`, `observe`
/// signals and `domkit` event delegation.
///
/// Route patterns support `:param` segments and a trailing `*` (or `*name`)
/// wildcard. Specificity always wins regardless of registration order:
/// static segments beat `:param`, which beats `*`.
library;

export 'matcher.dart';
export 'src/router.dart' show Router;
