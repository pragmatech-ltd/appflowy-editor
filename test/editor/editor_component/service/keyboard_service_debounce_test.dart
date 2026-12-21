import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/non_delta_input_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';

import '../../../new/infra/testable_editor.dart';

// The text input service puts this before the line's text.
const _placeholder = ' ';

// The window mobile IMEs get to combine their updates in.
const _mobileDebounce = Duration(milliseconds: 10);

// Past the debounce window and the editor's history seal timer.
const _afterHistorySeal = Duration(milliseconds: 100);

void main() {
  // The keyboard's own copy: what it last typed, replaced by any editing state
  // the app sent after that.
  TextEditingValue? typed;
  var seenCalls = 0;

  setUp(() {
    typed = null;
    seenCalls = 0;
    NonDeltaTextInputService.debugInputDebounceOverride = _mobileDebounce;
  });

  tearDown(() {
    NonDeltaTextInputService.debugInputDebounceOverride = null;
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

  // Sends what the keyboard types without letting the debounce window pass
  // unless [settle] is true.
  Future<void> sendFromKeyboard(
    WidgetTester tester,
    String text, {
    required bool composing,
    bool settle = true,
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
    await (settle ? tester.pumpAndSettle() : tester.pump());
  }

  Future<TestableEditor> editorWithCaret(
    WidgetTester tester,
    String line,
    int caret,
  ) async {
    final editor = tester.editor..addParagraph(initialText: line);
    await editor.startTesting();
    await editor.updateSelection(
      Selection.collapsed(Position(path: [0], offset: caret)),
    );

    return editor;
  }

  // A change from outside the keyboard, like a sync merge, without letting the
  // debounce window pass.
  Future<void> replaceInLine(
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
  }

  String lineText(TestableEditor editor) =>
      editor.nodeAtPath([0])!.delta!.toPlainText();

  TextRange composingOf(WidgetTester tester) => tester
      .state<KeyboardServiceWidgetState>(find.byType(KeyboardServiceWidget))
      .textInputService
      .composingTextRange!;

  group('keyboard update pending in the debounce window', () {
    testWidgets(
        'when text changes before a pending keystroke then the keystroke lands after it',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 10);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Phone Annas');
      expect(
        editor.selection,
        Selection.collapsed(Position(path: [0], offset: 11)),
      );
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Annas',
          selection: TextSelection.collapsed(offset: 12),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when text changes after a pending keystroke then the keystroke is kept',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna today', 4);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      await replaceInLine(
        editor,
        start: 10,
        end: 15,
        text: 'tomorrow',
        caret: 4,
      );
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Calls Anna tomorrow');
      expect(
        editor.selection,
        Selection.collapsed(Position(path: [0], offset: 5)),
      );
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Calls Anna tomorrow',
          selection: TextSelection.collapsed(offset: 6),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when text changes on both sides of a pending keystroke then the keystroke is dropped',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna today', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      await replaceInLine(
        editor,
        start: 0,
        end: 15,
        text: 'Phone Anna tomorrow',
        caret: 10,
      );
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Phone Anna tomorrow');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Anna tomorrow',
          selection: TextSelection.collapsed(offset: 11),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when a change moves the caret away from a pending keystroke then the keystroke is dropped',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 0);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Phone Anna');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Anna',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when text changes inside a pending composing range then the update is dropped',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '${_placeholder}Call Anna',
          selection: TextSelection.collapsed(offset: 10),
          composing: TextRange(start: 6, end: 10),
        ),
      );
      await tester.pump();

      // when
      await replaceInLine(editor, start: 7, end: 8, text: 'j', caret: 9);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Call Anja');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Call Anja',
          selection: TextSelection.collapsed(offset: 10),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when text changes with no pending keystroke then the keyboard gets the new text',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);

      // when
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 10);
      await tester.pumpAndSettle();
      await sendFromKeyboard(tester, 's', composing: false);

      // then
      expect(lineText(editor), 'Phone Annas');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Annas',
          selection: TextSelection.collapsed(offset: 12),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when text changes before a pending composing step then the composition stays on the composed text',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 'か', composing: true);
      await sendFromKeyboard(tester, 'かな', composing: true);
      await sendFromKeyboard(tester, 'かなに', composing: true, settle: false);

      // when
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 12);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Phone Annaかなに');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Annaかなに',
          selection: TextSelection.collapsed(offset: 14),
          composing: TextRange(start: 11, end: 14),
        ),
      );
      expect(composingOf(tester), const TextRange(start: 10, end: 13));

      // when
      await sendFromKeyboard(tester, '仮名に', composing: false);

      // then
      expect(lineText(editor), 'Phone Anna仮名に');
      await editor.dispose();
    });
  });

  group('keyboard updates around a pending update', () {
    testWidgets(
        'when a tap moves the caret to another block then the pending keystroke is dropped',
        (tester) async {
      // given
      final editor = tester.editor
        ..addParagraph(initialText: 'Buy milk')
        ..addParagraph(initialText: 'Call Anna');
      await editor.startTesting();
      await editor.updateSelection(
        Selection.collapsed(Position(path: [1], offset: 9)),
      );
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      final tapped = editor.editorState.updateSelectionWithReason(
        Selection.collapsed(Position(path: [0], offset: 8)),
        reason: SelectionUpdateReason.uiEvent,
      );
      await tester.pumpAndSettle();
      await tapped;

      // then
      expect(lineText(editor), 'Buy milk');
      expect(editor.nodeAtPath([1])!.delta!.toPlainText(), 'Call Anna');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Buy milk',
          selection: TextSelection.collapsed(offset: 9),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when a tap lands on the caret position then the pending keystroke is kept and the keyboard and editor agree',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      final tapped = editor.editorState.updateSelectionWithReason(
        Selection.collapsed(Position(path: [0], offset: 9)),
        reason: SelectionUpdateReason.uiEvent,
      );
      await tester.pumpAndSettle();
      await tapped;

      // then
      expect(lineText(editor), 'Call Annas');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Call Annas',
          selection: TextSelection.collapsed(offset: 11),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when the editor widget is disposed with a pending keystroke then the keystroke still reaches the document',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      await tester.pumpWidget(const SizedBox());
      await tester.pump(_afterHistorySeal);

      // then
      expect(lineText(editor), 'Call Annas');
      await editor.dispose();
    });

    testWidgets(
        'when the keyboard undoes a pending keystroke then the editor keeps the old text',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      typed = const TextEditingValue(
        text: '${_placeholder}Call Anna',
        selection: TextSelection.collapsed(offset: 10),
      );
      tester.testTextInput.updateEditingValue(typed!);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Call Anna');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Call Anna',
          selection: TextSelection.collapsed(offset: 10),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when text changes again after a dropped keystroke then the merged text is kept',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 0);

      // when
      await replaceInLine(editor, start: 10, end: 10, text: '!', caret: 0);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Phone Anna!');
      await editor.dispose();
    });

    testWidgets(
        'when text changes before a pending backspace then the backspace deletes the same character',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Annas', 10);
      typed = const TextEditingValue(
        text: '${_placeholder}Call Anna',
        selection: TextSelection.collapsed(offset: 10),
      );
      tester.testTextInput.updateEditingValue(typed!);
      await tester.pump();

      // when
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 11);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Phone Anna');
      expect(
        editor.selection,
        Selection.collapsed(Position(path: [0], offset: 10)),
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
        'when text changes before a pending conversion then the converted text replaces the composition',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 'か', composing: true);
      await sendFromKeyboard(tester, 'かな', composing: true);
      await sendFromKeyboard(tester, 'かなに', composing: true);
      await sendFromKeyboard(tester, '仮名に', composing: false, settle: false);

      // when
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 13);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Phone Anna仮名に');
      expect(
        editor.selection,
        Selection.collapsed(Position(path: [0], offset: 13)),
      );
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Anna仮名に',
          selection: TextSelection.collapsed(offset: 14),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when text changes twice before a pending keystroke then the keystroke follows both changes',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);

      // when
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 10);
      await replaceInLine(editor, start: 0, end: 0, text: 'Dear ', caret: 15);
      await tester.pumpAndSettle();

      // then
      expect(lineText(editor), 'Dear Phone Annas');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Dear Phone Annas',
          selection: TextSelection.collapsed(offset: 17),
        ),
      );
      await editor.dispose();
    });

    testWidgets(
        'when the keyboard types again after a rebase then both keystrokes land after the change',
        (tester) async {
      // given
      final editor = await editorWithCaret(tester, 'Call Anna', 9);
      await sendFromKeyboard(tester, 's', composing: false, settle: false);
      await replaceInLine(editor, start: 0, end: 4, text: 'Phone', caret: 10);

      // when
      await sendFromKeyboard(tester, 't', composing: false);

      // then
      expect(lineText(editor), 'Phone Annast');
      expect(
        keyboardValue(tester),
        const TextEditingValue(
          text: '${_placeholder}Phone Annast',
          selection: TextSelection.collapsed(offset: 13),
        ),
      );
      await editor.dispose();
    });
  });
}
