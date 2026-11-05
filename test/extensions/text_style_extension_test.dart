import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TextStyleExtensions::', () {
    const style = TextStyle(
      color: Colors.blue,
      backgroundColor: Colors.white,
      fontSize: 14,
      height: 100,
      wordSpacing: 2,
      fontWeight: FontWeight.w700,
    );

    const otherStyle = TextStyle(
      color: Colors.red,
      backgroundColor: Colors.black,
      fontSize: 12,
      height: 10,
      wordSpacing: 1,
    );
    test('combine', () {
      final result = style.combine(otherStyle);
      expect(result.color, Colors.red);
      expect(result.backgroundColor, Colors.black);
      expect(result.fontSize, 12);
      expect(result.height, 10);
      expect(result.wordSpacing, 1);
    });

    test('combine - return this', () {
      final result = style.combine(null);
      expect(result, style);
    });

    test('combine - return null with inherit', () {
      final styleCopy = otherStyle.copyWith(inherit: false);
      final result = style.combine(styleCopy);
      expect(result, styleCopy);
    });
  });

  group('TextSpanExtensions::', () {
    void onEnter(PointerEnterEvent event) {}
    void onExit(PointerExitEvent event) {}

    test('updateTextStyle keeps the pointer callbacks of every span', () {
      final span = TextSpan(
        children: [
          TextSpan(
            text: 'link',
            style: const TextStyle(fontSize: 12),
            mouseCursor: SystemMouseCursors.click,
            onEnter: onEnter,
            onExit: onExit,
          ),
        ],
      );

      final result = span.updateTextStyle(const TextStyle(color: Colors.red));
      final child = result.children!.single as TextSpan;

      expect(child.style?.color, Colors.red);
      expect(child.mouseCursor, SystemMouseCursors.click);
      expect(child.onEnter, onEnter);
      expect(child.onExit, onExit);
    });

    test('updateTextStyle resizes inline decoration text for the text size',
        () {
      final recognizer = TapGestureRecognizer();
      final decoration = AppFlowyInlineDecorationTextSpan(
        text: 'i',
        style: const TextStyle(
          fontFamily: 'Icons',
          color: Colors.blue,
          fontSize: 8,
          letterSpacing: 4,
        ),
        recognizer: recognizer,
        fontSizeRatio: 0.5,
        letterSpacingRatio: 0.25,
      );
      final span = TextSpan(children: [decoration]);

      final result = span.updateTextStyle(
        const TextStyle(fontSize: 32, color: Colors.red, fontFamily: 'Body'),
      );
      final resized =
          result.children!.single as AppFlowyInlineDecorationTextSpan;

      expect(resized.style?.fontSize, 16);
      expect(resized.style?.letterSpacing, 8);
      expect(resized.style?.fontFamily, 'Icons');
      expect(resized.style?.color, Colors.blue);
      expect(resized.recognizer, recognizer);
      expect(resized.fontSizeRatio, 0.5);
      expect(resized.letterSpacingRatio, 0.25);
      recognizer.dispose();
    });

    test('updateTextStyle keeps inline decoration text as it is', () {
      const decoration = AppFlowyInlineDecorationTextSpan(
        text: '\u2060',
        style: TextStyle(fontSize: 12),
      );
      const span = TextSpan(children: [decoration]);

      final result = span.updateTextStyle(const TextStyle(color: Colors.red));

      expect(result.children!.single, same(decoration));
    });
  });
}
