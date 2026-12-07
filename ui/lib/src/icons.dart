import 'package:web/web.dart';

const _svg = 'http://www.w3.org/2000/svg';

/// 24×24 outline icons, drawn with `currentColor`.
enum Icon {
  star('M12 3.5l2.6 5.3 5.9.9-4.25 4.1 1 5.85L12 16.9l-5.25 2.75 1-5.85L3.5 9.7l5.9-.9z'),
  clock('M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zm0 4v5l3.5 2'),
  pencil('M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4'),
  trash('M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6'),
  restore('M4 12a8 8 0 1 0 2.5-5.8M4 4v5h5'),
  close('M6 6l12 12M18 6L6 18');

  new(this.path);

  final String path;

  /// A fresh `<svg>` element, hidden from assistive technology (the button
  /// around it carries the label).
  SVGSVGElement build() {
    final svg = document.createElementNS(_svg, 'svg') as SVGSVGElement
      ..setAttribute('viewBox', '0 0 24 24')
      ..setAttribute('aria-hidden', 'true')
      ..setAttribute('class', 'icon');
    final p = document.createElementNS(_svg, 'path')..setAttribute('d', path);
    svg.appendChild(p);
    return svg;
  }
}
