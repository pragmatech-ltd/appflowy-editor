import 'dart:math';
import 'dart:ui';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inline_decoration_test_helpers.dart';

void main() async {
  setUpAll(() async {
    await AppFlowyEditorLocalizations.load(const Locale('en'));
  });

  group('AppFlowyInlineDecorationSpan', () {
    testWidgets('a paragraph without decorations keeps offsets one to one',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: {nestKey: true})
        ..insert('x', attributes: {placeholderKey: true})
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final renderParagraph = paragraph.renderParagraph;
      final selectable = paragraph.selectable;

      for (var offset = 0; offset <= paragraph.length; offset++) {
        final caret =
            selectable.getCursorRectInPosition(paragraph.position(offset))!;
        final expected = renderParagraph.getOffsetForCaret(
          TextPosition(offset: offset),
          Rect.zero,
        );
        expect(
          caret.left,
          closeTo(max(0, expected.dx - caret.width / 2), testTolerance),
        );
      }

      final line = paragraph.lineRect;
      for (var x = line.left; x <= line.right; x += sweepStep) {
        final global = Offset(x, line.center.dy);
        expect(
          paragraph.hitTest(global),
          renderParagraph
              .getPositionForOffset(renderParagraph.globalToLocal(global))
              .offset,
        );
      }

      final rects = selectable.getRectsInSelection(
        Selection.single(path: [0], startOffset: 1, endOffset: 8),
      );
      final boxes = renderParagraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 1, extentOffset: 8),
            boxHeightStyle: BoxHeightStyle.max,
          )
          .map((box) => box.toRect())
          .toList();
      expect(rects, boxes);
      await settle(tester);
    });

    testWidgets('a leading decoration is drawn after the caret of its insert',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: decorations([0]))
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final decoration = paragraph.decorationRect(3);

      expect(paragraph.caretX(3), closeTo(decoration.left, testTolerance));
      expect(paragraph.caretX(4), greaterThan(decoration.right));
      expectStrictlyIncreasing([
        for (var offset = 0; offset <= paragraph.length; offset++)
          paragraph.caretX(offset),
      ]);
      expect(
        paragraph
            .hitSweep(decoration.left, decoration.right, decoration.center.dy)
            .toSet(),
        {3},
      );
      final line = paragraph.lineRect;
      expect(
        paragraph.hitTest(Offset(line.right - 1, line.center.dy)),
        paragraph.length,
      );
      await settle(tester);
    });

    testWidgets('a selection that starts at a leading decoration covers it',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: decorations([0]))
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final decoration = paragraph.decorationRect(3);

      final link = paragraph.selectionRects(3, 7);
      expectContinuous(link);
      expect(unionOf(link).left, closeTo(decoration.left, testTolerance));
      expect(unionOf(link).right, greaterThan(decoration.right));

      final before = paragraph.selectionRects(0, 3);
      expect(unionOf(before).right, closeTo(decoration.left, testTolerance));

      final whole = paragraph.selectionRects(0, paragraph.length);
      expectContinuous(whole);
      expect(
        unionOf(whole).right,
        closeTo(paragraph.caretX(10), testTolerance),
      );
      await settle(tester);
    });

    testWidgets('word selection next to a decoration selects the word',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: decorations([0]))
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final selectable = paragraph.selectable;
      final word = Selection.single(path: [0], startOffset: 3, endOffset: 7);

      expect(
        selectable.getWordBoundaryInPosition(paragraph.position(3)),
        word,
      );
      expect(
        selectable.getWordBoundaryInPosition(paragraph.position(5)),
        word,
      );

      final insideWord = Offset(
        (paragraph.caretX(4) + paragraph.caretX(5)) / 2,
        paragraph.lineRect.center.dy,
      );
      expect(selectable.getWordBoundaryInOffset(insideWord), word);

      final onDecoration = paragraph.decorationRect(3).center;
      final edge = selectable.getWordEdgeInOffset(onDecoration)!;
      expect(edge.start.offset, 3);
      await settle(tester);
    });

    testWidgets('a trailing decoration is drawn after the end of its insert',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: decorations([4]))
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final decoration = paragraph.decorationRect(3);

      expect(paragraph.caretX(7), closeTo(decoration.left, testTolerance));
      expect(paragraph.caretX(8), greaterThan(decoration.right));
      expectStrictlyIncreasing([
        for (var offset = 0; offset <= paragraph.length; offset++)
          paragraph.caretX(offset),
      ]);
      expect(
        paragraph
            .hitSweep(decoration.left, decoration.right, decoration.center.dy)
            .toSet(),
        {7},
      );
      await settle(tester);
    });

    testWidgets('a decoration at the end of the paragraph keeps the end offset',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: decorations([4]));
      final paragraph = await pumpTestParagraph(tester, delta);
      final decoration = paragraph.decorationRect(3);
      final line = paragraph.lineRect;

      expect(paragraph.caretX(7), closeTo(decoration.left, testTolerance));
      expect(
        paragraph.hitTest(Offset(line.right - 1, line.center.dy)),
        paragraph.length,
      );
      expect(
        paragraph
            .hitSweep(decoration.left, decoration.right, decoration.center.dy)
            .toSet(),
        {7},
      );
      await settle(tester);
    });

    testWidgets('a decoration in the middle of an insert maps around it',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: decorations([2]))
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final decoration = paragraph.decorationRect(3);

      expect(paragraph.caretX(5), closeTo(decoration.left, testTolerance));
      expect(paragraph.caretX(6), greaterThan(decoration.right));
      expectStrictlyIncreasing([
        for (var offset = 0; offset <= paragraph.length; offset++)
          paragraph.caretX(offset),
      ]);
      expect(
        paragraph
            .hitSweep(decoration.left, decoration.right, decoration.center.dy)
            .toSet(),
        {5},
      );
      final rects = paragraph.selectionRects(4, 6);
      expectContinuous(rects);
      expect(unionOf(rects).left, lessThan(decoration.left));
      expect(unionOf(rects).right, greaterThan(decoration.right));
      await settle(tester);
    });

    testWidgets('multiple and adjacent decorations map to one offset each',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: decorations([0, 0, 2, 4]))
        ..insert(' cd')
        ..insert('Link', attributes: decorations([0]))
        ..insert('ef');
      final paragraph = await pumpTestParagraph(tester, delta);
      final first = paragraph.decorationRect(3);
      final second = paragraph.decorationRect(3, 1);
      final middle = paragraph.decorationRect(3, 2);
      final trailing = paragraph.decorationRect(3, 3);
      final link = paragraph.decorationRect(10);

      expect(paragraph.caretX(3), closeTo(first.left, testTolerance));
      expect(paragraph.caretX(5), closeTo(middle.left, testTolerance));
      expect(paragraph.caretX(7), closeTo(trailing.left, testTolerance));
      expect(paragraph.caretX(10), closeTo(link.left, testTolerance));
      expectStrictlyIncreasing([
        for (var offset = 0; offset <= paragraph.length; offset++)
          paragraph.caretX(offset),
      ]);
      expect(
        paragraph.hitSweep(first.left, second.right, first.center.dy).toSet(),
        {3},
      );
      expect(
        paragraph.hitSweep(middle.left, middle.right, middle.center.dy).toSet(),
        {5},
      );
      expect(
        paragraph
            .hitSweep(trailing.left, trailing.right, trailing.center.dy)
            .toSet(),
        {7},
      );
      expect(
        paragraph.hitSweep(link.left, link.right, link.center.dy).toSet(),
        {10},
      );
      final line = paragraph.lineRect;
      expect(
        paragraph.hitTest(Offset(line.right - 1, line.center.dy)),
        paragraph.length,
      );
      final rects = paragraph.selectionRects(0, paragraph.length);
      expectContinuous(rects);
      expect(unionOf(rects).left, lessThanOrEqualTo(line.left + testTolerance));
      expect(unionOf(rects).right, greaterThan(link.right));
      await settle(tester);
    });

    for (final title in ['📚 Reading list', '👨‍👩‍👧 Family', 'éclair']) {
      testWidgets('hit tests next to a decoration never split "$title"',
          (tester) async {
        final delta = Delta()
          ..insert('ab ')
          ..insert(title, attributes: decorations([0]))
          ..insert(' cd');
        final paragraph = await pumpTestParagraph(tester, delta);
        final boundaries = paragraph.graphemeBoundaries;
        final decoration = paragraph.decorationRect(3);
        final line = paragraph.lineRect;

        final hits = paragraph.hitSweep(line.left, line.right, line.center.dy);
        expect(
          paragraph.codePointBoundaries.containsAll(hits),
          isTrue,
          reason: '$hits',
        );
        expect(
          paragraph
              .hitSweep(decoration.left, decoration.right, decoration.center.dy)
              .toSet(),
          {3},
        );
        expect(paragraph.caretX(3), closeTo(decoration.left, testTolerance));
        expectStrictlyIncreasing([
          for (final offset in boundaries.toList()..sort())
            paragraph.caretX(offset),
        ]);
        expect(
          paragraph.hitTest(Offset(line.right - 1, line.center.dy)),
          paragraph.length,
        );
        await settle(tester);
      });
    }

    testWidgets('a decoration in a right-to-left paragraph maps in reverse',
        (tester) async {
      final delta = Delta()
        ..insert('אב ')
        ..insert('שלום', attributes: decorations([0]))
        ..insert(' גד');
      final paragraph = await pumpTestParagraph(
        tester,
        delta,
        textDirection: blockComponentTextDirectionRTL,
      );
      final decoration = paragraph.decorationRect(3);

      expect(paragraph.caretX(3), closeTo(decoration.right, testTolerance));
      expect(paragraph.caretX(4), lessThan(decoration.left));
      final carets = [
        for (var offset = 0; offset <= paragraph.length; offset++)
          -paragraph.caretX(offset),
      ];
      expectStrictlyIncreasing(carets);
      expect(
        paragraph
            .hitSweep(decoration.left, decoration.right, decoration.center.dy)
            .toSet(),
        {3},
      );
      final rects = paragraph.selectionRects(3, 7);
      expectContinuous(rects);
      expect(unionOf(rects).right, closeTo(decoration.right, testTolerance));
      await settle(tester);
    });

    testWidgets('a right-to-left title keeps its first letter in front',
        (tester) async {
      const title = 'שלום עולם';
      final delta = Delta()
        ..insert('ab ')
        ..insert(title, attributes: decorations([0]))
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final boundaries = paragraph.graphemeBoundaries;
      final decoration = paragraph.decorationRect(3);
      final line = paragraph.lineRect;

      final firstLetter = unionOf(paragraph.selectionRects(3, 4));
      final rest = unionOf(paragraph.selectionRects(4, 3 + title.length));
      expect(
        firstLetter.right,
        greaterThanOrEqualTo(rest.right - testTolerance),
      );
      final hits = paragraph.hitSweep(line.left, line.right, line.center.dy);
      expect(boundaries.containsAll(hits), isTrue, reason: '$hits');
      expect(
        paragraph
            .hitSweep(decoration.left, decoration.right, decoration.center.dy)
            .toSet(),
        {3},
      );
      await settle(tester);
    });

    testWidgets('an insert whose spans skip characters falls back safely',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert(
          'Note',
          attributes: {
            ...decorations([0]),
            truncateKey: 2,
          },
        )
        ..insert(' cd ')
        ..insert('Link', attributes: decorations([0]))
        ..insert('ef');
      final paragraph = await pumpTestParagraph(tester, delta);
      final link = paragraph.decorationRect(11);
      final line = paragraph.lineRect;

      for (var offset = 0; offset <= paragraph.length; offset++) {
        expect(
          paragraph.selectable
              .getCursorRectInPosition(paragraph.position(offset)),
          isNotNull,
        );
      }
      final hits = paragraph.hitSweep(line.left, line.right, line.center.dy);
      expect(hits.every((hit) => hit >= 0 && hit <= paragraph.length), isTrue);
      expect(paragraph.caretX(11), closeTo(link.left, testTolerance));
      expect(
        paragraph.hitSweep(link.left, link.right, link.center.dy).toSet(),
        {11},
      );
      expect(paragraph.caretX(12), greaterThan(link.right));
      await settle(tester);
    });
  });
}
