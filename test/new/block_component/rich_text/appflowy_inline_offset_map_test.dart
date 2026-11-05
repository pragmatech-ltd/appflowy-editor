import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/block_component/rich_text/appflowy_inline_offset_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _icon = AppFlowyInlineDecorationSpan(child: SizedBox());

void main() {
  group('AppFlowyInlineOffsetMap', () {
    test('is null for spans without decorations', () {
      final map = AppFlowyInlineOffsetMap.fromInserts([
        (const TextSpan(text: 'ab'), 2),
        (
          const TextSpan(children: [TextSpan(text: 'cd')]),
          2,
        ),
        (const WidgetSpan(child: SizedBox()), 1),
      ]);

      expect(map, isNull);
    });

    test('maps a decoration to the document offset in front of it', () {
      final map = AppFlowyInlineOffsetMap.fromInserts([
        (const TextSpan(text: 'ab'), 2),
        (
          const TextSpan(children: [_icon, TextSpan(text: 'No')]),
          2,
        ),
      ])!;

      expect(map.paragraphLength, 5);
      expect([
        for (var i = 0; i <= 2 + 2; i++) map.toParagraph(i),
      ], [
        0,
        1,
        2,
        4,
        5,
      ]);
      expect(map.toParagraphAfterDecorations(2), 3);
      expect([
        for (var i = 0; i <= 5; i++) map.toDocument(i),
      ], [
        0,
        1,
        2,
        2,
        3,
        4,
      ]);
      expect(map.decorations, [const TextRange(start: 2, end: 3)]);
    });

    test('maps paragraph-only text like a decoration', () {
      final map = AppFlowyInlineOffsetMap.fromInserts([
        (
          const TextSpan(
            children: [
              AppFlowyInlineDecorationTextSpan(text: '\u2068\u2060'),
              _icon,
              AppFlowyInlineDecorationTextSpan(text: '\u2060'),
              TextSpan(text: 'No'),
              AppFlowyInlineDecorationTextSpan(text: '\u2069'),
            ],
          ),
          2,
        ),
        (const TextSpan(text: 'x'), 1),
      ])!;

      expect(map.paragraphLength, 8);
      expect([for (var i = 0; i <= 3; i++) map.toParagraph(i)], [0, 5, 6, 8]);
      expect(
        [for (var i = 0; i <= 3; i++) map.toParagraphAfterDecorations(i)],
        [4, 5, 7, 8],
      );
      expect([
        for (var i = 0; i <= 8; i++) map.toDocument(i),
      ], [
        0,
        0,
        0,
        0,
        0,
        1,
        2,
        2,
        3,
      ]);
      expect(map.decorations, [
        const TextRange(start: 0, end: 2),
        const TextRange(start: 2, end: 3),
        const TextRange(start: 3, end: 4),
        const TextRange(start: 6, end: 7),
      ]);
    });

    test('keeps ordinary placeholders one to one next to a decoration', () {
      final map = AppFlowyInlineOffsetMap.fromInserts([
        (const TextSpan(text: 'a'), 1),
        (const WidgetSpan(child: SizedBox()), 1),
        (
          const TextSpan(children: [_icon, TextSpan(text: 'b')]),
          1,
        ),
      ])!;

      expect([for (var i = 0; i <= 3; i++) map.toParagraph(i)], [0, 1, 2, 4]);
      expect([
        for (var i = 0; i <= 4; i++) map.toDocument(i),
      ], [
        0,
        1,
        2,
        2,
        3,
      ]);
    });

    test('falls back to one to one offsets inside a mismatched insert', () {
      final map = AppFlowyInlineOffsetMap.fromInserts([
        (
          const TextSpan(children: [_icon, TextSpan(text: 'No')]),
          4,
        ),
        (
          const TextSpan(children: [_icon, TextSpan(text: 'x')]),
          1,
        ),
      ])!;

      expect([
        for (var i = 0; i <= 5; i++) map.toParagraph(i),
      ], [
        0,
        1,
        2,
        3,
        3,
        5,
      ]);
      expect([
        for (var i = 0; i <= 5; i++) map.toDocument(i),
      ], [
        0,
        1,
        2,
        3,
        4,
        5,
      ]);
      expect(map.decorations, [const TextRange(start: 3, end: 4)]);
    });

    test('converts selections and ranges', () {
      final map = AppFlowyInlineOffsetMap.fromInserts([
        (const TextSpan(text: 'a'), 1),
        (
          const TextSpan(children: [_icon, TextSpan(text: 'bc')]),
          2,
        ),
      ])!;

      expect(
        map.toParagraphSelection(
          const TextSelection(baseOffset: 3, extentOffset: 1),
        ),
        const TextSelection(baseOffset: 4, extentOffset: 1),
      );
      expect(
        map.toDocumentRange(const TextRange(start: 1, end: 4)),
        const TextRange(start: 1, end: 3),
      );
      expect(map.toDocumentRange(TextRange.empty), TextRange.empty);
    });

    test('shifts offsets outside the map one to one', () {
      final map = AppFlowyInlineOffsetMap.fromInserts([
        (
          const TextSpan(children: [_icon, TextSpan(text: 'a')]),
          1,
        ),
      ])!;

      expect(map.toParagraph(-1), -1);
      expect(map.toParagraph(3), 4);
      expect(map.toDocument(-1), -1);
      expect(map.toDocument(4), 3);
    });
  });
}
