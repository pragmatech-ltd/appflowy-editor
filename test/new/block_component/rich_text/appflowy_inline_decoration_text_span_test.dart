import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inline_decoration_test_helpers.dart';

/// Wide enough for the text of 'aaaa bbbb cccc ' and the text icon, but not
/// for the first word of the link title after them.
const _narrowTextWidth = 300.0;

const _wrapPrefix = 'aaaa bbbb cccc ';
const _textScale = 2.0;

const _longWord = 'Averyveryverylongsingleword_without_spaces';

/// Less than half a line, so two rects on one line are closer than this.
const _lineTolerance = 8.0;

Attributes get _link => {linkKey: true};

Attributes get _textLink => {textLinkKey: true};

/// The editor width whose text area is [textWidth] wide.
double _editorWidth(double textWidth) =>
    textWidth + const EditorStyle.desktop().padding.horizontal;

/// The global box of the text icon of the link that starts at [linkStart].
Rect _textIconBox(WidgetTester tester, TestParagraph paragraph, int linkStart) {
  final converter = tester.state(find.byType(AppFlowyRichText))
      as AppFlowyRichTextOffsetConverter;

  return paragraph.paragraphBox(
    converter.toParagraphOffset(linkStart) + firstStrongIsolate.length,
  );
}

bool _sameLine(Rect a, Rect b) =>
    (a.center.dy - b.center.dy).abs() < _lineTolerance;

Rect _caretRect(TestParagraph paragraph, int offset) {
  final selectable = paragraph.selectable;
  final rect = selectable.getCursorRectInPosition(paragraph.position(offset))!;

  return rect.shift(selectable.localToGlobal(Offset.zero));
}

double _maxRight(List<Rect> rects) =>
    rects.map((rect) => rect.right).reduce((a, b) => a > b ? a : b);

double _minLeft(List<Rect> rects) =>
    rects.map((rect) => rect.left).reduce((a, b) => a < b ? a : b);

void main() async {
  setUpAll(() async {
    await AppFlowyEditorLocalizations.load(const Locale('en'));
  });

  group('AppFlowyInlineDecorationTextSpan', () {
    testWidgets('paragraph-only text keeps document offsets one to one',
        (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: _link)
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
      final hits = paragraph.hitSweep(line.left, line.right, line.center.dy);
      expect(
        hits.every((hit) => hit >= 0 && hit <= paragraph.length),
        isTrue,
      );
      expect(hits.last, paragraph.length);
      final rects = paragraph.selectionRects(3, 7);
      expectContinuous(rects);
      expect(unionOf(rects).left, closeTo(decoration.left, testTolerance));
      expect(
        paragraph.selectable.getWordBoundaryInPosition(paragraph.position(3)),
        Selection.single(path: [0], startOffset: 3, endOffset: 7),
      );
      await settle(tester);
    });

    testWidgets('a word joiner wraps a text icon with the first word',
        (tester) async {
      final delta = Delta()
        ..insert(_wrapPrefix)
        ..insert('Quarterly planning', attributes: _textLink);
      final paragraph = await pumpTestParagraph(
        tester,
        delta,
        width: _editorWidth(_narrowTextWidth),
      );
      final linkStart = _wrapPrefix.length;
      final decoration = _textIconBox(tester, paragraph, linkStart);
      final firstLetter = _caretRect(paragraph, linkStart + 1);
      final prefix = _caretRect(paragraph, 1);

      expect(_sameLine(decoration, firstLetter), isTrue);
      expect(_sameLine(decoration, prefix), isFalse);
      await settle(tester);
    });

    testWidgets('a long title breaks inside its word, not before the icon',
        (tester) async {
      final delta = Delta()
        ..insert('aaaa ')
        ..insert(_longWord, attributes: _textLink);
      final paragraph = await pumpTestParagraph(
        tester,
        delta,
        width: _editorWidth(_narrowTextWidth),
      );
      final decoration = _textIconBox(tester, paragraph, 5);
      final firstLetter = _caretRect(paragraph, 6);
      final lastLetter = _caretRect(paragraph, paragraph.length);

      expect(_sameLine(decoration, firstLetter), isTrue);
      expect(_sameLine(firstLetter, lastLetter), isFalse);
      await settle(tester);
    });

    testWidgets('an isolate puts the icon before a right-to-left title',
        (tester) async {
      const title = 'שלום עולם';
      final delta = Delta()
        ..insert('ab ')
        ..insert(title, attributes: _link)
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final decoration = paragraph.decorationRect(3);
      final firstLetter = paragraph
          .selectionRects(3, 4)
          .where((rect) => rect.right <= decoration.left + testTolerance)
          .toList();
      final rest = paragraph.selectionRects(4, 3 + title.length);

      expect(
        decoration.left,
        greaterThanOrEqualTo(_maxRight(rest) - testTolerance),
      );
      expect(
        _maxRight(firstLetter),
        greaterThanOrEqualTo(_maxRight(rest) - testTolerance),
      );
      expect(_maxRight(firstLetter), lessThanOrEqualTo(decoration.left + 1));
      expect(
        paragraph
            .hitSweep(decoration.left, decoration.right, decoration.center.dy)
            .toSet(),
        {3},
      );
      await settle(tester);
    });

    testWidgets('an isolate puts the icon before a left-to-right title',
        (tester) async {
      const title = 'Alpha beta';
      final delta = Delta()
        ..insert('אב ')
        ..insert(title, attributes: _link)
        ..insert(' גד');
      final paragraph = await pumpTestParagraph(
        tester,
        delta,
        textDirection: blockComponentTextDirectionRTL,
      );
      final decoration = paragraph.decorationRect(3);
      final rest = paragraph.selectionRects(4, 3 + title.length);

      expect(
        decoration.right,
        lessThanOrEqualTo(_minLeft(rest) + testTolerance),
      );
      expect(_caretRect(paragraph, 4).left, greaterThan(decoration.right));
      expect(
        paragraph
            .hitSweep(decoration.left, decoration.right, decoration.center.dy)
            .toSet(),
        {3},
      );
      await settle(tester);
    });

    testWidgets('a decoration next to an ordinary widget span maps both',
        (tester) async {
      final delta = Delta()
        ..insert('ab')
        ..insert('x', attributes: {placeholderKey: true})
        ..insert('Note', attributes: decorations([0]))
        ..insert('cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final decoration = paragraph.decorationRect(3);

      expect(paragraph.caretX(3), closeTo(decoration.left, testTolerance));
      expect(paragraph.caretX(2), lessThan(paragraph.caretX(3)));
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
      final widgetCenter = Offset(
        (paragraph.caretX(2) + paragraph.caretX(3)) / 2,
        decoration.center.dy,
      );
      expect(paragraph.hitTest(widgetCenter), anyOf(2, 3));
      expectContinuous(paragraph.selectionRects(0, paragraph.length));
      await settle(tester);
    });

    testWidgets('the rich text converts offsets for overlays', (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: _link);
      await pumpTestParagraph(tester, delta);

      final converter = tester.state(find.byType(AppFlowyRichText))
          as AppFlowyRichTextOffsetConverter;

      expect(converter.toParagraphOffset(3), 3);
      expect(converter.toParagraphOffset(4), 8);
      expect(converter.toParagraphOffset(7), 11);
      expect(converter.toDocumentOffset(6), 3);
      expect(converter.toDocumentOffset(8), 4);
      await settle(tester);
    });

    testWidgets('a text icon maps like a widget decoration', (tester) async {
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: _textLink)
        ..insert(' cd');
      final paragraph = await pumpTestParagraph(tester, delta);
      final icon = _textIconBox(tester, paragraph, 3);

      expect(paragraph.caretX(3), closeTo(icon.left, testTolerance));
      expect(paragraph.caretX(4), greaterThan(icon.right));
      expect(
        paragraph.hitSweep(icon.left, icon.right, icon.center.dy).toSet(),
        {3},
      );
      final rects = paragraph.selectionRects(3, 7);
      expect(unionOf(rects).left, icon.left);
      expect(rects.every((rect) => rect.width > 0), isTrue, reason: '$rects');
      expect(rects.first.left, icon.left);
      await settle(tester);
    });

    testWidgets('a text icon keeps its recognizer and stays out of semantics',
        (tester) async {
      final semantics = tester.ensureSemantics();
      textIconTaps.clear();
      final delta = Delta()
        ..insert('ab ')
        ..insert('Note', attributes: _textLink);
      final paragraph = await pumpTestParagraph(tester, delta);

      await tester.tapAt(_textIconBox(tester, paragraph, 3).center);
      await tester.pumpAndSettle();

      expect(textIconTaps, [3]);
      expect(
        find.semantics.byPredicate((node) => node.label.contains(textIcon)),
        findsNothing,
      );
      expect(find.semantics.byLabel('ab Note'), findsOneWidget);
      semantics.dispose();
      await settle(tester);
    });

    for (final selection in [(1, 6), (2, 6), (1, 3)]) {
      testWidgets(
          'selection boxes ${selection.$1}..${selection.$2} over empty lines '
          'match the same text without a decoration', (tester) async {
        Future<List<Rect>> rectsWith(Attributes? attributes) async {
          final delta = Delta()
            ..insert('x\n\n')
            ..insert('Note', attributes: attributes);
          final paragraph = await pumpTestParagraph(tester, delta);

          return paragraph.selectionRects(selection.$1, selection.$2);
        }

        final plain = await rectsWith(null);
        final decorated = await rectsWith(_textLink);

        expect(
          decorated.first.top,
          closeTo(plain.first.top, testTolerance),
        );
        expect(
          decorated.map((rect) => rect.top.round()).toSet(),
          plain.map((rect) => rect.top.round()).toSet(),
        );
        await settle(tester);
      });
    }

    testWidgets('the letter spacing of decoration text follows the text scale',
        (tester) async {
      Future<double> iconWidth(double textScaleFactor) async {
        final delta = Delta()
          ..insert('ab ')
          ..insert('Note', attributes: _textLink);
        final paragraph = await pumpTestParagraph(
          tester,
          delta,
          textScaleFactor: textScaleFactor,
        );

        return _textIconBox(tester, paragraph, 3).width;
      }

      final unscaled = await iconWidth(1);
      final scaled = await iconWidth(_textScale);

      expect(unscaled, closeTo(textIconFontSize + textIconGap, testTolerance));
      expect(scaled, closeTo(unscaled * _textScale, testTolerance));
      await settle(tester);
    });
  });
}
