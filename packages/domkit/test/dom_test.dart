@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

/// A fresh container attached to the document for each test.
late HTMLElement root;

void main() {
  setUp(() {
    root = el('div', id: 'root');
    document.body!.appendChild(root);
  });
  tearDown(() => root.remove());

  group('queries', () {
    setUp(() {
      root.innerHTML =
          '<button id="run" class="b">Run</button>'
                  ' <ul><li class="row">a</li><li class="row">b</li></ul>'
              .toJS;
    });

    test(r'$ finds an element in the document or within a scope', () {
      final run = $<HTMLButtonElement>('#run');
      expect(run.textContent, 'Run');
      final ul = $<HTMLElement>('ul');
      expect($<HTMLElement>('.row', within: ul).textContent, 'a');
    });

    test(r'$ throws a StateError naming the selector and scope', () {
      expect(
        () => $<HTMLElement>('#missing', within: root),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', allOf(contains('"#missing"'), contains('<div#root>'))),
        ),
      );
      expect(
        () => $<HTMLElement>('#nope'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('the document'))),
      );
    });

    test(r'$$ returns all matches in order, or an empty list', () {
      final rows = $$<HTMLElement>('.row', within: root);
      expect(rows.map((r) => r.textContent), ['a', 'b']);
      expect($$<HTMLElement>('.none'), isEmpty);
    });

    test('escapeAttr escapes quotes and backslashes for attribute selectors', () {
      const value = r'a "b" \c';
      root.appendChild(el('span', attrs: {'data-tag': value}, text: 'ok'));
      expect($<HTMLElement>('[data-tag="${escapeAttr(value)}"]', within: root).textContent, 'ok');
    });
  });

  group('builders', () {
    test('el sets id, classes, attributes, text and children', () {
      final child = el('span', text: 'child');
      final b = el<HTMLButtonElement>(
        'button',
        id: 'x',
        classes: ['chip', 'on'],
        attrs: {'aria-pressed': 'false', 'type': 'button'},
        text: 'g',
        children: [child],
      );
      expect(b.localName, 'button');
      expect(b.id, 'x');
      expect(b.className, 'chip on');
      expect(b.getAttribute('aria-pressed'), 'false');
      expect(b.type, 'button');
      expect(b.textContent, 'gchild');
      expect(b.lastChild, child);
    });

    test('text creates a text node', () {
      final t = text('<b>');
      expect(t.nodeType, Node.TEXT_NODE);
      root.appendChild(t);
      expect(root.innerHTML.toString(), '&lt;b&gt;');
    });

    test('replaceChildren swaps and clears children', () {
      root.appendChild(el('p'));
      replaceChildren(root, [el('i'), text('t')]);
      expect(root.innerHTML.toString(), '<i></i>t');
      replaceChildren(root, const []);
      expect(root.childNodes.length, 0);
    });
  });

  group('events', () {
    test('on listens until disposed', () {
      final b = el('button');
      root.appendChild(b);
      var clicks = 0;
      final stop = on(b, 'click', (e) {
        expect(e.type, 'click');
        clicks++;
      });
      b.click();
      stop();
      b.click();
      stop(); // idempotent
      expect(clicks, 1);
    });

    test('on with capture sees the event before the target', () {
      final b = el('button');
      root.appendChild(b);
      final order = <String>[];
      final scope = Disposer()
        ..add(on(b, 'click', (_) => order.add('target')))
        ..add(on(root, 'click', (_) => order.add('capture'), capture: true));
      b.click();
      scope.dispose();
      b.click();
      expect(order, ['capture', 'target']);
    });

    test('delegate matches descendants, including ones added later', () {
      final list = el(
        'ul',
        children: [
          el('li', classes: ['row'], text: 'a'),
        ],
      );
      root.appendChild(list);
      final hits = <String?>[];
      final stop = delegate(list, 'click', '.row', (e, row) => hits.add(row.textContent));
      final late = el(
        'li',
        classes: ['row'],
        children: [el('b', text: 'b')],
      );
      list.appendChild(late);
      $<HTMLElement>('li', within: list).click();
      $<HTMLElement>('b', within: late).click(); // inner element
      list.click(); // not on a row
      stop();
      late.click();
      expect(hits, ['a', 'b']);
    });

    test('delegate ignores matches outside the root', () {
      final outer = el('div', classes: ['row']);
      final inner = el('div');
      final target = el('span');
      inner.appendChild(target);
      outer.appendChild(inner);
      root.appendChild(outer);
      var hits = 0;
      final stop = delegate(inner, 'click', '.row', (_, _) => hits++);
      target.click();
      stop();
      expect(hits, 0);
    });
  });

  group('helpers', () {
    test('toggleClass adds, removes and flips', () {
      final e = el('div');
      expect(toggleClass(e, 'on', true), isTrue);
      expect(toggleClass(e, 'on', true), isTrue);
      expect(toggleClass(e, 'on', false), isFalse);
      expect(toggleClass(e, 'on'), isTrue);
      expect(e.classList.contains('on'), isTrue);
    });

    test('setAttr and setBoolAttr set and remove attributes', () {
      final e = el('div');
      setAttr(e, 'title', 'hi');
      expect(e.getAttribute('title'), 'hi');
      setAttr(e, 'title', null);
      expect(e.hasAttribute('title'), isFalse);
      setBoolAttr(e, 'hidden', true);
      expect(e.getAttribute('hidden'), '');
      setBoolAttr(e, 'hidden', false);
      expect(e.hasAttribute('hidden'), isFalse);
    });

    test('setAria writes aria-* with booleans as true/false', () {
      final e = el('button');
      setAria(e, 'pressed', true);
      expect(e.getAttribute('aria-pressed'), 'true');
      setAria(e, 'pressed', false);
      expect(e.getAttribute('aria-pressed'), 'false');
      setAria(e, 'colindex', 3);
      expect(e.getAttribute('aria-colindex'), '3');
      setAria(e, 'pressed', null);
      expect(e.hasAttribute('aria-pressed'), isFalse);
    });

    test('focus and focusFirst move focus', () {
      final disabled = el('button', attrs: {'disabled': ''});
      final input = el('input');
      final after = el('button');
      root
        ..appendChild(el('span'))
        ..appendChild(disabled)
        ..appendChild(input)
        ..appendChild(after);
      expect(focusFirst(root), input);
      expect(document.activeElement, input);
      focus(after, preventScroll: true);
      expect(document.activeElement, after);
      expect(focusFirst(el('div')), isNull);
    });

    test('focusFirst skips hidden, inert and fieldset-disabled elements', () {
      final hidden = el('button', attrs: {'hidden': ''});
      final styled = el('button', attrs: {'style': 'display:none'});
      final inert = el('div', attrs: {'inert': ''}, children: [el('button')]);
      final fieldset = el('fieldset', attrs: {'disabled': ''}, children: [el('input')]);
      final editable = el('div', attrs: {'contenteditable': ''});
      root
        ..appendChild(hidden)
        ..appendChild(styled)
        ..appendChild(inert)
        ..appendChild(fieldset)
        ..appendChild(editable);
      expect(focusFirst(root), editable);
      expect(document.activeElement, editable);
    });

    test('focusableSelector covers every contenteditable form', () {
      for (final value in ['', 'true', 'plaintext-only']) {
        expect(
          el('div', attrs: {'contenteditable': value}).matches(focusableSelector),
          isTrue,
          reason: 'contenteditable="$value"',
        );
      }
    });
  });

  group('bindings', () {
    test('bindText follows a signal, with optional formatting', () {
      final n = Signal(1);
      final label = el('span');
      final other = el('span');
      final scope = Disposer()
        ..add(bindText(n, label))
        ..add(bindText(n, other, (v) => 'n=$v'));
      expect(label.textContent, '1');
      expect(other.textContent, 'n=1');
      n.value = 2;
      expect(label.textContent, '2');
      expect(other.textContent, 'n=2');
      scope.dispose();
      n.value = 3;
      expect(label.textContent, '2');
    });

    test('bindText renders null as empty text', () {
      final s = Signal<String?>('x');
      final label = el('span');
      final stop = bindText(s, label);
      s.value = null;
      expect(label.textContent, '');
      stop();
    });

    test('bindClass toggles a class', () {
      final on = Signal(false);
      final e = el('div');
      final stop = bindClass(on, e, 'active');
      expect(e.classList.contains('active'), isFalse);
      on.value = true;
      expect(e.classList.contains('active'), isTrue);
      stop();
      on.value = false;
      expect(e.classList.contains('active'), isTrue);
    });

    test('bindAttr sets and removes an attribute', () {
      final title = Signal<String?>('a');
      final e = el('div');
      final stop = bindAttr(title, e, 'title');
      expect(e.getAttribute('title'), 'a');
      title.value = null;
      expect(e.hasAttribute('title'), isFalse);
      stop();
    });

    test('bindList re-renders all items and disposes item scopes', () {
      final items = Signal(['a', 'b']);
      final list = el('ul');
      var released = 0;
      final stop = bindList(items, list, (item, scope) {
        scope.add(() => released++);
        return el('li', text: item);
      });
      expect(list.textContent, 'ab');
      items.value = ['c'];
      expect(list.textContent, 'c');
      expect(released, 2);
      items.value = [];
      expect(list.childNodes.length, 0);
      expect(released, 3);
      stop();
      items.value = ['z'];
      expect(list.childNodes.length, 0);
    });

    test('a binding whose first render throws is released', () {
      final n = Signal(0);
      var formats = 0;
      expect(
        () => bindText(n, el('span'), (v) {
          formats++;
          throw StateError('format');
        }),
        throwsStateError,
      );
      final title = computed<String?>(() => n.value == 0 ? throw StateError('attr') : 'x');
      final e = el('div');
      expect(() => bindAttr(title, e, 'title'), throwsStateError);
      var released = 0;
      var builds = 0;
      final items = Signal([1, 2]);
      expect(
        () => bindList(items, el('ul'), (item, scope) {
          builds++;
          scope.add(() => released++);
          if (item == 2) throw StateError('build');
          return text('$item');
        }),
        throwsStateError,
      );
      expect(released, 2); // both items registered before the throw
      n.value = 1;
      items.value = [3];
      expect(formats, 1);
      expect(e.hasAttribute('title'), isFalse);
      expect(builds, 2);
    });

    test('bindList does not track signals read by the builder', () {
      final items = Signal([1]);
      final other = Signal(0);
      var builds = 0;
      final stop = bindList(items, el('ul'), (item, _) {
        builds++;
        return text('$item${other.value}');
      });
      other.value = 1;
      expect(builds, 1);
      stop();
    });
  });
}
