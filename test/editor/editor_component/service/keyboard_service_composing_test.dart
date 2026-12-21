import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../new/infra/testable_editor.dart';

// The text input service puts this before the line's text.
const _placeholder = ' ';

void main() {
  // The keyboard's own copy: what it last typed, replaced by any editing state
  // the app sent after that.
  TextEditingValue? typed;
  var seenCalls = 0;

  setUp(() {
    typed = null;
    seenCalls = 0;
  });

  TextEditingValue keyboardValue(WidgetTester tester) {
    final log = tester.testTextInput.log;
    final appSentState = log
        .skip(seenCalls)
        .any((call) => call.method == 'TextInput.setEditingState');
    seenCalls = log.length;
    if (appSentState || typed == null) {
      typed = TextEditingValue.fromJSON(tester.testTextInput.editingState!);
    }

    return typed!;
  }

  Future<void> sendFromKeyboard(
    WidgetTester tester,
    String text, {
    required bool composing,
  }) async {
    final current = keyboardValue(tester);
    final range = current.composing.isValid
        ? current.composing
        : TextRange(start: current.selection.start, end: current.selection.end);
    final end = range.start + text.length;
    typed = TextEditingValue(
      text: current.text.replaceRange(range.start, range.end, text),
      selection: TextSelection.collapsed(offset: end),
      composing:
          composing ? TextRange(start: range.start, end: end) : TextRange.empty,
    );
    tester.testTextInput.updateEditingValue(typed!);
    await tester.pumpAndSettle();
  }

  Future<TestableEditor> composeAt(
    WidgetTester tester,
    String line,
    int caret,
    String word,
  ) async {
    final editor = tester.editor..addParagraph(initialText: line);
    await editor.startTesting();
    await editor.updateSelection(
      Selection.collapsed(Position(path: [0], offset: caret)),
    );
    for (var i = 1; i <= word.length; i++) {
      await sendFromKeyboard(tester, word.substring(0, i), composing: true);
    }

    return editor;
  }

  Future<void> replaceInLine(
    WidgetTester tester,
    TestableEditor editor, {
    required int start,
    required int end,
    required String text,
    required int caret,
  }) async {
    final transaction = editor.editorState.transaction
      ..replaceText(editor.nodeAtPath([0])!, start, end - start, text)
      ..afterSelection =
          Selection.collapsed(Position(path: [0], offset: caret));
    await editor.editorState.apply(transaction);
    await tester.pumpAndSettle();
  }

  KeyboardServiceWidgetState keyboardService(WidgetTester tester) =>
      tester.state<KeyboardServiceWidgetState>(
        find.byType(KeyboardServiceWidget),
      );

  TextRange composingOf(WidgetTester tester) =>
      keyboardService(tester).textInputService.composingTextRange!;

  group('keyboard composing range after a transaction', () {
    testWidgets(
        'text changed before the composition shifts the composing range',
        (tester) async {
      final editor = await composeAt(tester, 'Call Anna', 9, 'かな');

      await replaceInLine(
        tester,
        editor,
        start: 0,
        end: 4,
        text: 'Phone',
        caret: 12,
      );

      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Annaかな',
          selection: TextSelection.collapsed(offset: 13),
          composing: TextRange(start: 11, end: 13),
        ),
      );
      expect(composingOf(tester), const TextRange(start: 10, end: 12));
      await editor.dispose();
    });

    testWidgets(
        'committing after a change before the composition replaces the composed word',
        (tester) async {
      final editor = await composeAt(tester, 'Call Anna', 9, 'かな');
      await replaceInLine(
        tester,
        editor,
        start: 0,
        end: 4,
        text: 'Phone',
        caret: 12,
      );

      await sendFromKeyboard(tester, '仮名です', composing: false);

      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), 'Phone Anna仮名です');
      expect(
        editor.selection,
        Selection.collapsed(Position(path: [0], offset: 14)),
      );
      await editor.dispose();
    });

    testWidgets('text changed after the composition keeps the composing range',
        (tester) async {
      final editor = await composeAt(tester, 'Call Anna today', 4, 'かな');

      await replaceInLine(
        tester,
        editor,
        start: 12,
        end: 17,
        text: 'tomorrow',
        caret: 6,
      );

      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Callかな Anna tomorrow',
          selection: TextSelection.collapsed(offset: 7),
          composing: TextRange(start: 5, end: 7),
        ),
      );
      expect(composingOf(tester), const TextRange(start: 4, end: 6));
      await editor.dispose();
    });

    testWidgets('a change inside the composed text clears the composing range',
        (tester) async {
      final editor = await composeAt(tester, 'Call Anna', 9, 'かな');

      await replaceInLine(
        tester,
        editor,
        start: 10,
        end: 11,
        text: 'ね',
        caret: 11,
      );

      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Call Annaかね',
          selection: TextSelection.collapsed(offset: 12),
        ),
      );
      expect(composingOf(tester), TextRange.empty);
      expect(keyboardService(tester).enableIMEShortcuts, isTrue);
      await editor.dispose();
    });

    testWidgets('without a composition the keyboard gets no composing range',
        (tester) async {
      final editor = tester.editor..addParagraph(initialText: 'Call Anna');
      await editor.startTesting();
      await editor.updateSelection(
        Selection.collapsed(Position(path: [0], offset: 9)),
      );

      await replaceInLine(
        tester,
        editor,
        start: 0,
        end: 4,
        text: 'Phone',
        caret: 10,
      );

      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Anna',
          selection: TextSelection.collapsed(offset: 11),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'text removed before the composition shifts the composing range left',
        (tester) async {
      final editor = await composeAt(tester, 'Call Anna', 9, 'かな');

      await replaceInLine(
        tester,
        editor,
        start: 0,
        end: 4,
        text: 'Cal',
        caret: 10,
      );

      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Cal Annaかな',
          selection: TextSelection.collapsed(offset: 11),
          composing: TextRange(start: 9, end: 11),
        ),
      );
      expect(composingOf(tester), const TextRange(start: 8, end: 10));
      await editor.dispose();
    });

    testWidgets(
        'composing more after a shift keeps the shifted composing start',
        (tester) async {
      final editor = await composeAt(tester, 'Call Anna', 9, 'かな');
      await replaceInLine(
        tester,
        editor,
        start: 0,
        end: 4,
        text: 'Phone',
        caret: 12,
      );

      await sendFromKeyboard(tester, 'かなに', composing: true);

      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), 'Phone Annaかなに');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Annaかなに',
          selection: TextSelection.collapsed(offset: 14),
          composing: TextRange(start: 11, end: 14),
        ),
      );
      expect(composingOf(tester), const TextRange(start: 10, end: 13));
      await editor.dispose();
    });

    testWidgets(
        'text changed on both sides of the composition clears the composing range',
        (tester) async {
      final editor = await composeAt(tester, 'Call Anna today', 4, 'かな');

      await replaceInLine(
        tester,
        editor,
        start: 0,
        end: 17,
        text: 'Phoneかな Anna tomorrow',
        caret: 7,
      );

      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phoneかな Anna tomorrow',
          selection: TextSelection.collapsed(offset: 8),
        ),
      );
      expect(composingOf(tester), TextRange.empty);
      await editor.dispose();
    });

    testWidgets('deleting the composed text clears the composing range',
        (tester) async {
      final editor = await composeAt(tester, 'Call Anna', 9, 'かな');

      await replaceInLine(
        tester,
        editor,
        start: 9,
        end: 11,
        text: '',
        caret: 9,
      );

      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Call Anna',
          selection: TextSelection.collapsed(offset: 10),
        ),
      );
      expect(composingOf(tester), TextRange.empty);
      await editor.dispose();
    });

    testWidgets(
        'a composition starting with a space is not mapped onto the placeholder',
        (tester) async {
      final editor = await composeAt(tester, 'a', 1, ' b');

      await replaceInLine(
        tester,
        editor,
        start: 0,
        end: 2,
        text: '',
        caret: 1,
      );

      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}b',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      expect(composingOf(tester), TextRange.empty);
      await editor.dispose();
    });

    testWidgets(
        'composing over a selection across paragraphs keeps the composing range',
        (tester) async {
      final editor = tester.editor
        ..addParagraph(initialText: 'Buy milk')
        ..addParagraph(initialText: 'Call Anna');
      await editor.startTesting();
      await editor.updateSelection(
        Selection(
          start: Position(path: [0], offset: 4),
          end: Position(path: [1], offset: 4),
        ),
      );

      await sendFromKeyboard(tester, 'か', composing: true);

      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), 'Buy か Anna');
      expect(
        keyboardValue(tester).composing,
        const TextRange(start: 5, end: 6),
      );
      expect(composingOf(tester), const TextRange(start: 4, end: 5));
      await editor.dispose();
    });
  });
}
