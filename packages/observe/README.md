# observe

Minimal reactive state for a hand-rolled UI: writable `Signal`s, lazily
derived `computed` values, `effect`s that re-run when what they read changes,
`batch` to coalesce writes, and `Disposer` to release effects (and anything
else with a dispose callback) together.

```dart
import 'package:observe/observe.dart';

final count = Signal(0);
final label = computed(() => 'n=${count.value}');
final scope = Disposer()..add(effect(() => print(label.value))); // n=0

batch(() {
  count.value = 1;
  count.value = 2;
}); // prints n=2 once
scope.dispose(); // the effect stops
```

Semantics in brief:

- Dependencies are tracked automatically and re-collected on every run.
- Writing a value `==` to the current one notifies nobody; so does a computed
  whose result is unchanged. Values are compared, not watched: replace a list
  rather than mutating it.
- Effects run synchronously after a write (or after the outermost `batch`),
  once each, never with a stale computed (no glitches in diamonds).
- `peek()` and `untracked()` read without subscribing.
- A computed that throws caches the error: reads rethrow it until a source
  it read changes, and dependents keep tracking it. An effect that throws on
  its first run is disposed before the error propagates; an effect cycle is
  cut off with a `StateError` without stopping other effects.
- A computed with no observers holds no subscriptions and needs no disposal.

Deliberately does not: provide reactive collections, async streams, an owner
tree for nested effects, or a component model. Nested effects must be added
to a `Disposer` by hand.

- Platform: pure Dart (VM and web); no dependencies.
- Tests: `dart test`

Origin: copied from regx (local repository, no remote) at commit `5be105b`,
`packages/observe`. dmarks is its home from then on; it was brought
up to `very_good_analysis` on arrival.
