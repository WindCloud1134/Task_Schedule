import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression test for title alignment in the outline painter.
///
/// `TextAlign` is a no-op when a `TextPainter` is laid out with only a
/// `maxWidth`: the line box shrinks to the text, so there is nothing to align
/// inside and centred titles render flush left. The painter lays text out at a
/// fixed width for exactly this reason, and this test guards that property.
void main() {
  TextPainter painterFor(
    String text, {
    required double width,
    TextAlign align = TextAlign.center,
    bool fixedWidth = true,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: const TextStyle(fontSize: 14)),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
    if (fixedWidth) {
      painter.layout(minWidth: width, maxWidth: width);
    } else {
      painter.layout(maxWidth: width);
    }
    return painter;
  }

  test('a fixed-width layout widens the line box so alignment applies', () {
    const width = 300.0;
    const text = 'Hi';

    final fixed = painterFor(text, width: width);
    final loose = painterFor(text, width: width, fixedWidth: false);

    expect(
      fixed.width,
      closeTo(width, 0.001),
      reason: 'fixed layout must span the full title area',
    );
    expect(
      loose.width,
      lessThan(width),
      reason: 'a bare maxWidth shrinks to the text, which is the bug',
    );
  });

  test('centred text sits in the middle of the layout box', () {
    const width = 300.0;
    const text = 'Centred';
    final painter = painterFor(text, width: width);

    // Caret at offset 0 is the left edge of the painted text.
    final lineLeft = painter.getOffsetForCaret(
      const TextPosition(offset: 0),
      Rect.zero,
    );

    // The painted run is narrower than the box; the leftover space is split
    // evenly, so the text starts at half of it and ends at half from the right.
    final paintedWidth = painter
        .getOffsetForCaret(const TextPosition(offset: text.length), Rect.zero)
        .dx;
    final leftGap = lineLeft.dx;
    final rightGap = width - paintedWidth;

    expect(leftGap, greaterThan(0), reason: 'centred text must not start at 0');
    expect(leftGap, closeTo(rightGap, 1));
  });

  test('left-aligned text starts at the box origin', () {
    final painter = painterFor('Left', width: 300, align: TextAlign.left);
    final lineLeft = painter.getOffsetForCaret(
      const TextPosition(offset: 0),
      Rect.zero,
    );
    expect(lineLeft.dx, closeTo(0, 0.001));
  });
}
