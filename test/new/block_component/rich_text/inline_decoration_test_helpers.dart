import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// The code unit offsets inside an insert where the test decorator draws a
/// decoration.
const decorationsKey = 'test_decorations';

/// The number of code units the test decorator drops from the end of an
/// insert, so that its spans no longer account for every character.
const truncateKey = 'test_truncate';

/// Makes the test decorator wrap the insert in nested text spans.
const nestKey = 'test_nest';

/// Makes the test decorator draw the insert as an ordinary widget span.
const placeholderKey = 'test_placeholder';

/// Makes the test decorator draw the insert like a decorated link: a
/// decoration glued to the title by word joiners, all inside a first strong
/// isolate.
const linkKey = 'test_link';

/// Makes the test decorator draw the insert like a link with a text icon:
/// [textIcon] glued to the title by word joiners, all inside a first strong
/// isolate. A tap on the icon adds the insert's index to [textIconTaps].
const textLinkKey = 'test_text_link';

/// A neutral glyph, like an icon font glyph drawn as text.
const textIcon = '\u25A0';

/// A size of its own, like an icon font glyph, so the icon is a run of its
/// own.
const textIconFontSize = 12.0;

/// The letter spacing after the text icon: the gap between it and the title.
const textIconGap = 4.0;

final textIconTaps = <int>[];

const firstStrongIsolate = '\u2068';
const popDirectionalIsolate = '\u2069';
const wordJoiner = '\u2060';

const decorationWidth = 24.0;
const decorationHeight = 10.0;
const testTolerance = 0.5;
const sweepStep = 1.0;

Attributes decorations(List<int> offsets) => {decorationsKey: offsets};

Key decorationKey(int index, int decoration) =>
    ValueKey('decoration-$index-$decoration');

InlineSpan decorateForTest(
  BuildContext context,
  Node node,
  int index,
  TextInsert text,
  TextSpan before,
  TextSpan after,
) {
  final attributes = text.attributes ?? const {};
  if (attributes[placeholderKey] == true) {
    return const WidgetSpan(
      child: SizedBox(width: decorationWidth, height: decorationHeight),
    );
  }
  if (attributes[nestKey] == true) {
    return TextSpan(
      children: [
        TextSpan(
          children: [TextSpan(text: text.text, style: before.style)],
        ),
      ],
    );
  }
  if (attributes[textLinkKey] == true) {
    return TextSpan(
      children: [
        const AppFlowyInlineDecorationTextSpan(text: firstStrongIsolate),
        AppFlowyInlineDecorationTextSpan(
          text: textIcon,
          style: const TextStyle(
            fontSize: textIconFontSize,
            letterSpacing: textIconGap,
          ),
          recognizer: TapGestureRecognizer()
            ..onTap = () => textIconTaps.add(index),
        ),
        const AppFlowyInlineDecorationTextSpan(text: wordJoiner),
        TextSpan(text: text.text, style: before.style),
        const AppFlowyInlineDecorationTextSpan(text: popDirectionalIsolate),
      ],
    );
  }
  if (attributes[linkKey] == true) {
    return TextSpan(
      children: [
        const AppFlowyInlineDecorationTextSpan(
          text: '$firstStrongIsolate$wordJoiner',
        ),
        AppFlowyInlineDecorationSpan(
          alignment: PlaceholderAlignment.middle,
          child: SizedBox(
            key: decorationKey(index, 0),
            width: decorationWidth,
            height: decorationHeight,
          ),
        ),
        const AppFlowyInlineDecorationTextSpan(text: wordJoiner),
        TextSpan(text: text.text, style: before.style),
        const AppFlowyInlineDecorationTextSpan(text: popDirectionalIsolate),
      ],
    );
  }
  final offsets = attributes[decorationsKey];
  if (offsets is! List) {
    return before;
  }
  final truncate = attributes[truncateKey] as int? ?? 0;
  final content = text.text.substring(0, text.text.length - truncate);
  final children = <InlineSpan>[];
  var start = 0;
  for (var i = 0; i < offsets.length; i++) {
    final offset = offsets[i] as int;
    if (offset > start) {
      children.add(
        TextSpan(text: content.substring(start, offset), style: before.style),
      );
    }
    children.add(
      AppFlowyInlineDecorationSpan(
        alignment: PlaceholderAlignment.middle,
        child: SizedBox(
          key: decorationKey(index, i),
          width: decorationWidth,
          height: decorationHeight,
        ),
      ),
    );
    start = offset;
  }
  if (start < content.length) {
    children.add(TextSpan(text: content.substring(start), style: before.style));
  }

  return TextSpan(children: children);
}

class TestParagraph {
  TestParagraph(this.tester, this.editorState);

  final WidgetTester tester;
  final EditorState editorState;

  Node get node => editorState.getNodeAtPath([0])!;

  SelectableMixin get selectable => node.selectable!;

  int get length => node.delta!.length;

  String get text => node.delta!.toPlainText();

  RenderParagraph get renderParagraph {
    final finder = find.descendant(
      of: find.byType(AppFlowyRichText),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is RichText && widget.text.toPlainText().trim().isNotEmpty,
      ),
    );

    return tester.renderObject<RenderParagraph>(finder.first);
  }

  Rect decorationRect(int index, [int decoration = 0]) =>
      tester.getRect(find.byKey(decorationKey(index, decoration)));

  /// The global box of the paragraph position [paragraphOffset].
  Rect paragraphBox(int paragraphOffset) {
    final paragraph = renderParagraph;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(
        baseOffset: paragraphOffset,
        extentOffset: paragraphOffset + 1,
      ),
    );

    return boxes
        .map((box) => box.toRect().shift(paragraph.localToGlobal(Offset.zero)))
        .reduce((a, b) => a.expandToInclude(b));
  }

  Position position(int offset) => Position(path: [0], offset: offset);

  double caretX(int offset) {
    final rect = selectable.getCursorRectInPosition(position(offset))!;

    return selectable.localToGlobal(rect.center).dx;
  }

  int hitTest(Offset global) => selectable.getPositionInOffset(global).offset;

  List<Rect> selectionRects(int start, int end) => selectable
      .getRectsInSelection(
        Selection.single(path: [0], startOffset: start, endOffset: end),
      )
      .map((rect) => rect.shift(selectable.localToGlobal(Offset.zero)))
      .toList();

  Rect get lineRect {
    final box = renderParagraph;
    final topLeft = box.localToGlobal(Offset.zero);

    return topLeft & box.size;
  }

  List<int> hitSweep(double left, double right, double y) => [
        for (var x = left; x <= right; x += sweepStep) hitTest(Offset(x, y)),
      ];

  Set<int> get graphemeBoundaries {
    var offset = 0;

    return {
      0,
      for (final character in text.characters) offset += character.length,
    };
  }

  /// The offsets that do not split a surrogate pair. The test font draws
  /// every emoji of a ZWJ sequence on its own, so the paragraph itself may
  /// return offsets between them.
  Set<int> get codePointBoundaries {
    var offset = 0;

    return {
      0,
      for (final rune in text.runes) offset += rune > 0xFFFF ? 2 : 1,
    };
  }
}

Future<TestParagraph> pumpTestParagraph(
  WidgetTester tester,
  Delta delta, {
  String? textDirection,
  double textScaleFactor = 1,
  double? width,
}) async {
  final editorState = EditorState(
    document: Document.blank()
      ..insert(
        [0],
        [paragraphNode(delta: delta, textDirection: textDirection)],
      ),
  );
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        AppFlowyEditorLocalizations.delegate,
      ],
      supportedLocales: AppFlowyEditorLocalizations.delegate.supportedLocales,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: AppFlowyEditor(
              editorState: editorState,
              shrinkWrap: true,
              editorStyle: EditorStyle.desktop(
                textSpanDecorator: decorateForTest,
                textScaleFactor: textScaleFactor,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return TestParagraph(tester, editorState);
}

Future<void> settle(WidgetTester tester) =>
    tester.pumpAndSettle(const Duration(seconds: 1));

void expectStrictlyIncreasing(List<double> values) {
  for (var i = 1; i < values.length; i++) {
    expect(values[i], greaterThan(values[i - 1]), reason: '$i of $values');
  }
}

void expectContinuous(List<Rect> rects) {
  final sorted = [...rects]..sort((a, b) => a.left.compareTo(b.left));
  for (var i = 1; i < sorted.length; i++) {
    expect(
      sorted[i].left,
      lessThanOrEqualTo(sorted[i - 1].right + testTolerance),
      reason: 'gap between $i of $sorted',
    );
  }
}

Rect unionOf(List<Rect> rects) => rects.reduce((a, b) => a.expandToInclude(b));
