/// Minimal reactive state: `Signal`, `computed`, `effect`, `batch` and
/// `Disposer`.
///
/// Pure Dart; runs on the VM and in the browser.
library;

export 'src/core.dart' show Dispose, ReadonlySignal, Signal, batch, computed, effect, untracked;
export 'src/disposer.dart' show Disposer;
