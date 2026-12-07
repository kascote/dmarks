import 'package:observe/observe.dart';
import 'package:test/test.dart';

void main() {
  group('Signal', () {
    test('holds and updates a value', () {
      final s = Signal(1);
      expect(s.value, 1);
      s.value = 2;
      expect(s.peek(), 2);
      s.update((v) => v * 10);
      expect(s.value, 20);
    });
  });

  group('effect', () {
    test('runs immediately and on every change of a dependency', () {
      final s = Signal(0);
      final seen = <int>[];
      effect(() => seen.add(s.value));
      s
        ..value = 1
        ..value = 2;
      expect(seen, [0, 1, 2]);
    });

    test('does not run when an equal value is written', () {
      final s = Signal('a');
      var runs = 0;
      effect(() {
        s.value;
        runs++;
      });
      s.value = 'a';
      expect(runs, 1);
    });

    test('tracks only what the last run read (dynamic dependencies)', () {
      final useA = Signal(true);
      final a = Signal(0);
      final b = Signal(0);
      var runs = 0;
      effect(() {
        runs++;
        useA.value ? a.value : b.value;
      });
      b.value = 1; // not read yet
      expect(runs, 1);
      useA.value = false;
      expect(runs, 2);
      a.value = 1; // no longer read
      expect(runs, 2);
      b.value = 2;
      expect(runs, 3);
    });

    test('peek and untracked do not record dependencies', () {
      final a = Signal(0);
      final b = Signal(0);
      var runs = 0;
      effect(() {
        runs++;
        a.peek();
        untracked(() => b.value);
      });
      a.value = 1;
      b.value = 1;
      expect(runs, 1);
    });

    test('dispose stops notifications', () {
      final s = Signal(0);
      var runs = 0;
      final stop = effect(() {
        s.value;
        runs++;
      });
      stop();
      s.value = 1;
      expect(runs, 1);
      stop(); // idempotent
    });

    test('an effect may write signals other effects read', () {
      final a = Signal(1);
      final doubled = Signal(0);
      effect(() => doubled.value = a.value * 2);
      final seen = <int>[];
      effect(() => seen.add(doubled.value));
      a.value = 5;
      expect(seen, [2, 10]);
    });

    test('an effect cycle is reported instead of hanging', () {
      final s = Signal(0);
      expect(() => effect(() => s.value = s.value + 1), throwsStateError);
    });

    test('an effect that throws does not stop other effects', () {
      final s = Signal(0);
      var other = 0;
      effect(() {
        if (s.value == 1) throw StateError('boom');
      });
      effect(() => other = s.value);
      expect(() => s.value = 1, throwsStateError);
      expect(other, 1);
      s.value = 2;
      expect(other, 2);
    });
  });

  group('computed', () {
    test('derives from signals and is lazy and cached', () {
      final s = Signal(2);
      var computations = 0;
      final sq = computed(() {
        computations++;
        return s.value * s.value;
      });
      expect(computations, 0);
      expect(sq.value, 4);
      expect(sq.value, 4);
      expect(computations, 1);
      s.value = 3;
      expect(computations, 1);
      expect(sq.value, 9);
      expect(computations, 2);
    });

    test('is never stale when read without observers', () {
      final a = Signal(1);
      final b = computed(() => a.value + 1);
      final c = computed(() => b.value * 10);
      expect(c.value, 20);
      a.value = 5;
      expect(c.value, 60);
      expect(c.peek(), 60);
    });

    test('is never stale inside an effect (diamond, single run)', () {
      final a = Signal(1);
      final left = computed(() => a.value + 1);
      final right = computed(() => a.value * 2);
      final seen = <String>[];
      effect(() => seen.add('${left.value}/${right.value}'));
      a.value = 2;
      expect(seen, ['2/2', '3/4']);
    });

    test('does not notify dependents when its value is unchanged', () {
      final n = Signal(1);
      final isEven = computed(() => n.value.isEven);
      var runs = 0;
      effect(() {
        isEven.value;
        runs++;
      });
      n.value = 3;
      expect(runs, 1);
      n.value = 4;
      expect(runs, 2);
    });

    test('stops tracking when its last observer is disposed', () {
      final s = Signal(0);
      var computations = 0;
      final c = computed(() {
        computations++;
        return s.value;
      });
      final stop = effect(() => c.value);
      expect(computations, 1);
      stop();
      s
        ..value = 1
        ..value = 2;
      expect(computations, 1); // not recomputed eagerly
      expect(c.value, 2);
      expect(computations, 2);
    });

    test('reports a cycle', () {
      late final ReadonlySignal<int> c;
      c = computed(() => c.value + 1);
      expect(() => c.value, throwsStateError);
    });
  });

  group('batch', () {
    test('several writes cause one notification', () {
      final a = Signal(0);
      final b = Signal(0);
      final seen = <String>[];
      effect(() => seen.add('${a.value},${b.value}'));
      batch(() {
        a.value = 1;
        b.value = 2;
        a.value = 3;
      });
      expect(seen, ['0,0', '3,2']);
    });

    test('nests and returns the body result', () {
      final a = Signal(0);
      var runs = 0;
      effect(() {
        a.value;
        runs++;
      });
      final result = batch(() {
        batch(() => a.value = 1);
        expect(runs, 1); // inner batch does not flush
        a.value = 2;
        return 'done';
      });
      expect(result, 'done');
      expect(runs, 2);
    });
  });

  group('errors', () {
    test('a computed that throws while observed keeps its effects alive', () {
      final s = Signal(0);
      final c = computed(() => s.value == 1 ? throw Exception('boom') : s.value);
      final log = <Object>[];
      final log2 = <int>[];
      effect(() {
        try {
          log.add(c.value);
        } on Exception {
          log.add('err');
        }
      });
      effect(() => log2.add(s.value));
      s
        ..value = 1
        ..value = 2
        ..value = 3;
      expect(log, [0, 'err', 2, 3]);
      expect(log2, [0, 1, 2, 3]);
    });

    test('an effect that catches a computed error re-runs on change', () {
      final s = Signal(0);
      final c = computed(() => s.value == 0 ? throw Exception('bad') : s.value);
      final log = <Object>[];
      effect(() {
        try {
          log.add(c.value);
        } on Exception {
          log.add('err');
        }
      });
      s.value = 1;
      expect(log, ['err', 1]);
    });

    test('a computed caches its error until a source changes', () {
      final s = Signal(0);
      var computations = 0;
      final c = computed(() {
        computations++;
        if (s.value == 0) throw StateError('bad');
        return s.value;
      });
      expect(() => c.value, throwsStateError);
      expect(c.peek, throwsStateError);
      expect(computations, 1);
      s.value = 5;
      expect(c.value, 5);
    });

    test('an effect that throws on its first run is disposed', () {
      final s = Signal(0);
      var runs = 0;
      expect(
        () => effect(() {
          runs++;
          s.value;
          throw StateError('first');
        }),
        throwsStateError,
      );
      s.value = 1;
      expect(runs, 1);
    });

    test('batch rethrows the body error even if an effect throws', () {
      final s = Signal(0);
      effect(() {
        if (s.value == 1) throw StateError('effect');
      });
      expect(
        () => batch(() {
          s.value = 1;
          throw ArgumentError('body');
        }),
        throwsArgumentError,
      );
    });

    test('an effect cycle is cut short and spares other effects', () {
      final trigger = Signal(0);
      final loop = Signal(0);
      final seen = <int>[];
      var cycles = 0;
      effect(() {
        cycles++;
        final v = loop.value;
        if (trigger.value > 0) loop.value = v + 1;
      });
      effect(() => seen.add(trigger.value));
      expect(() => trigger.value = 1, throwsStateError);
      expect(seen, [0, 1]);
      expect(cycles, lessThan(200)); // stopped early, not after 100,000 runs
    });
  });

  group('Disposer', () {
    test('runs callbacks once, newest first', () {
      final calls = <int>[];
      final d = Disposer()
        ..add(() => calls.add(1))
        ..add(() => calls.add(2))
        ..dispose()
        ..dispose();
      expect(calls, [2, 1]);
      expect(d.isDisposed, isTrue);
    });

    test('runs callbacks added after disposal immediately', () {
      final d = Disposer()..dispose();
      var ran = false;
      d.add(() => ran = true);
      expect(ran, isTrue);
    });

    test('clear releases callbacks but stays usable', () {
      var calls = 0;
      Disposer()
        ..add(() => calls++)
        ..clear()
        ..add(() => calls++)
        ..dispose();
      expect(calls, 2);
    });

    test('keeps releasing after a callback throws, then rethrows', () {
      var ran = false;
      final d = Disposer()
        ..add(() => ran = true)
        ..add(() => throw StateError('x'));
      expect(d.dispose, throwsStateError);
      expect(ran, isTrue);
    });

    test('owns effects', () {
      final s = Signal(0);
      var runs = 0;
      Disposer()
        ..add(
          effect(() {
            s.value;
            runs++;
          }),
        )
        ..dispose();
      s.value = 1;
      expect(runs, 1);
    });
  });
}
