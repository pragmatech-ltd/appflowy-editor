import 'dart:async';
import 'dart:math';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/text_diff.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/text_input_service.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// string from flutter callback
const String _deleteBackwardSelectorName = 'deleteBackward:';

// The IME sends many updates in a row on mobile; they are combined over this window.
const Duration _mobileInputDebounce = Duration(milliseconds: 10);

class NonDeltaTextInputService extends TextInputService with TextInputClient {
  NonDeltaTextInputService({
    required super.onInsert,
    required super.onDelete,
    required super.onReplace,
    required super.onNonTextUpdate,
    required super.onPerformAction,
    super.contentInsertionConfiguration,
    super.onFloatingCursor,
  });

  @override
  TextRange? composingTextRange;

  @override
  bool get attached => _textInputConnection?.attached ?? false;

  @override
  AutofillScope? get currentAutofillScope => throw UnimplementedError();

  @override
  TextEditingValue? get currentTextEditingValue => _currentTextEditingValue;

  TextEditingValue? _currentTextEditingValue;

  set currentTextEditingValue(TextEditingValue? newValue) {
    _currentTextEditingValue = newValue;
  }

  TextInputConnection? _textInputConnection;

  // The IME value whose deltas wait in the debounce window, and its timer. Per
  // service, so another editor's input never cancels this one's.
  TextEditingValue? _pendingValue;
  Timer? _pendingTimer;

  // Set right before an attach that follows a tap: that attach drops the
  // pending update instead of moving it, unless it sends nothing.
  bool _dropPendingOnNextAttach = false;

  /// Replaces the platform's input debounce so host tests can use a mobile window.
  @visibleForTesting
  static Duration? debugInputDebounceOverride;

  Duration get _inputDebounce =>
      debugInputDebounceOverride ??
      (PlatformExtension.isMobile ? _mobileInputDebounce : Duration.zero);

  // when using gesture to move cursor on mobile, the floating cursor will be visible
  bool _isFloatingCursorVisible = false;

  // The editor passes through intermediate texts while applying IME deltas
  // (e.g. delete the selection, then insert), so attach must not remap then.
  // A depth, not a flag: applies overlap when a shortcut handler awaits a
  // picker. Merges landing meanwhile are not remapped; nothing composes then.
  int _applyDepth = 0;

  bool get _isApplyingDeltas => _applyDepth > 0;

  @override
  Future<bool> apply(List<TextEditingDelta> deltas) async {
    final formattedDeltas = deltas.map((e) => e.format()).toList();
    bool willApply = true;
    _applyDepth++;
    try {
      for (final delta in formattedDeltas) {
        _updateComposing(delta);
        if (delta is TextEditingDeltaInsertion) {
          if (!(await onInsert(delta))) willApply = false;
        } else if (delta is TextEditingDeltaDeletion) {
          if (!(await onDelete(delta))) willApply = false;
        } else if (delta is TextEditingDeltaReplacement) {
          if (!(await onReplace(delta))) willApply = false;
        } else if (delta is TextEditingDeltaNonTextUpdate) {
          if (!(await onNonTextUpdate(delta))) willApply = false;
        }
      }
    } finally {
      _applyDepth--;
    }

    return willApply;
  }

  @override
  void attach(
    TextEditingValue textEditingValue,
    TextInputConfiguration configuration,
  ) {
    final dropPending = _dropPendingOnNextAttach;
    _dropPendingOnNextAttach = false;
    final rawComposing = textEditingValue.composing >> _len;
    final unmappedValue = textEditingValue.format();
    final rebased =
        dropPending ? null : _rebasePendingUpdate(unmappedValue, rawComposing);
    final formattedValue = unmappedValue.copyWith(
      composing: rebased != null
          ? rawComposing.shift(rebased.shift)
          : rawComposing
              .mapTo(
                _isApplyingDeltas ? null : currentTextEditingValue?.text,
                unmappedValue.text,
              )
              .clampTo(unmappedValue.text.length),
    );
    if (!formattedValue.isValid() ||
        currentTextEditingValue == formattedValue) {
      return;
    }
    if (!_isApplyingDeltas && formattedValue.composing != rawComposing) {
      composingTextRange = formattedValue.composing << _len;
    }

    if (_textInputConnection == null ||
        _textInputConnection!.attached == false) {
      _textInputConnection = TextInput.attach(
        this,
        configuration,
      );
    }

    if (rebased == null) {
      _cancelPendingUpdate();
    } else {
      _scheduleApply(
        rebased.value,
        getTextEditingDeltas(formattedValue, rebased.value),
      );
    }

    _textInputConnection!
      ..setEditingState(rebased?.value ?? formattedValue)
      ..show();

    currentTextEditingValue = formattedValue;

    AppFlowyEditorLog.input.debug(
      'attach text editing value: $textEditingValue',
    );
  }

  /// Moves the IME update still waiting in the debounce window onto
  /// [newValue], the editor's text after a change from outside the IME, with
  /// the same rule as `mapTo` for the text the update touches (its edit,
  /// selection and composing). Null when nothing is pending, the text did not
  /// change, or the change reached that text.
  ({TextEditingValue value, int shift})? _rebasePendingUpdate(
    TextEditingValue newValue,
    TextRange editorComposing,
  ) {
    final oldValue = currentTextEditingValue;
    final pending = _pendingValue;
    if (_isApplyingDeltas ||
        oldValue == null ||
        pending == null ||
        oldValue.text == newValue.text) {
      return null;
    }

    final diff = getDiff(
      oldValue.text,
      pending.text,
      pending.selection.extentOffset,
    );
    final growth = pending.text.length - oldValue.text.length;
    var start = diff.start;
    var end = diff.start + diff.deleted.length;
    for (final range in [pending.selection, pending.composing]) {
      if (range.isValid) {
        start = min(start, range.start);
        end = max(end, range.end - growth);
      }
    }
    for (final range in [oldValue.selection, editorComposing]) {
      if (range.isValid) {
        start = min(start, range.start);
        end = max(end, range.end);
      }
    }

    final touched = TextRange(start: start, end: end)
        .clampTo(oldValue.text.length)
        .mapTo(oldValue.text, newValue.text)
        .clampTo(newValue.text.length);
    if (!touched.isValid) {
      return null;
    }
    final shift = touched.start - start;
    // The edit lands where the editor's selection is, so it must have moved with the text.
    final movedSelection = oldValue.selection.shift(shift);
    if (newValue.selection.baseOffset != movedSelection.baseOffset ||
        newValue.selection.extentOffset != movedSelection.extentOffset) {
      return null;
    }

    return (
      value: TextEditingValue(
        text: newValue.text.replaceRange(
          touched.start,
          touched.end,
          pending.text.substring(start, end + growth),
        ),
        selection: pending.selection.shift(shift),
        composing: pending.composing.shift(shift),
      ),
      shift: shift,
    );
  }

  @override
  void updateEditingValue(TextEditingValue value) {
    if (currentTextEditingValue == value) {
      // The keyboard undid what is still pending, e.g. a backspace right after a keystroke.
      _cancelPendingUpdate();

      return;
    }

    if (PlatformExtension.isIOS && _isFloatingCursorVisible) {
      // on iOS, when using gesture to move cursor, this function will be called
      // which may cause the unneeded delta being applied
      // so we ignore the updateEditingValue event when the floating cursor is visible
      AppFlowyEditorLog.editor.debug(
        'ignore updateEditingValue event when the floating cursor is visible',
      );

      return;
    }

    _scheduleApply(
      value,
      getTextEditingDeltas(currentTextEditingValue, value),
    );
  }

  // On mobile, the IME will send a lot of updateEditingValue events, so we
  // need to debounce it to combine them together.
  void _scheduleApply(TextEditingValue value, List<TextEditingDelta> deltas) {
    _cancelPendingUpdate();
    Future<void> applyValue() async {
      _pendingTimer = null;
      _pendingValue = null;
      final oldValue = _currentTextEditingValue?.copyWith();
      currentTextEditingValue = value;
      final willApply = await apply(deltas);
      if (!willApply) {
        currentTextEditingValue = oldValue;
        _textInputConnection?.setEditingState(oldValue!);
      }
    }

    final debounce = _inputDebounce;
    if (debounce == Duration.zero) {
      unawaited(applyValue());

      return;
    }
    _pendingValue = value;
    _pendingTimer = Timer(debounce, applyValue);
  }

  /// Makes the next [attach] drop the IME update still waiting in the debounce
  /// window if it sends a new editing state: after a tap moved the caret, the
  /// keystroke never belongs at the new place.
  void dropPendingUpdateOnNextAttach() => _dropPendingOnNextAttach = true;

  /// Drops the IME update still waiting in the debounce window.
  void _cancelPendingUpdate() {
    _pendingTimer?.cancel();
    _pendingTimer = null;
    _pendingValue = null;
  }

  @override
  void close() {
    keepEditorFocusNotifier.reset();
    currentTextEditingValue = null;
    composingTextRange = null;
    _textInputConnection?.close();
    _textInputConnection = null;
  }

  @override
  void updateCaretPosition(Size size, Matrix4 transform, Rect rect) {
    _textInputConnection
      ?..setEditableSizeAndTransform(size, transform)
      ..setCaretRect(rect)
      ..setComposingRect(rect.translate(0, rect.height));
  }

  @override
  void clearComposingTextRange() {
    composingTextRange = TextRange.empty;
  }

  @override
  void connectionClosed() {}

  @override
  void insertTextPlaceholder(Size size) {}

  @override
  Future<void> performAction(TextInputAction action) async {
    AppFlowyEditorLog.editor.debug('performAction: $action');

    return onPerformAction(action);
  }

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {
    AppFlowyEditorLog.editor.debug('performPrivateCommand: $action, $data');
  }

  @override
  void removeTextPlaceholder() {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void showToolbar() {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {
    switch (point.state) {
      case FloatingCursorDragState.Start:
        _isFloatingCursorVisible = true;
        break;

      case FloatingCursorDragState.Update:
        _isFloatingCursorVisible = true;
        break;

      case FloatingCursorDragState.End:
        _isFloatingCursorVisible = false;
        break;
    }

    onFloatingCursor?.call(point);
  }

  @override
  void didChangeInputControl(
    TextInputControl? oldControl,
    TextInputControl? newControl,
  ) {}

  @override
  void performSelector(String selectorName) {
    AppFlowyEditorLog.editor.debug('performSelector: $selectorName');

    final currentTextEditingValue = this.currentTextEditingValue?.unformat();
    if (currentTextEditingValue == null) {
      return;
    }

    if (selectorName == _deleteBackwardSelectorName) {
      final oldText = currentTextEditingValue.text;
      final selection = currentTextEditingValue.selection;
      final deleteRange = selection.isCollapsed
          ? TextRange(
              start: selection.start - 1,
              end: selection.end,
            )
          : selection;
      final deleteSelection = TextSelection(
        baseOffset: selection.baseOffset - 1,
        extentOffset: selection.extentOffset - 1,
      );

      if (!deleteRange.isValid) {
        return;
      }

      // valid the result
      onDelete(
        TextEditingDeltaDeletion(
          oldText: oldText,
          deletedRange: deleteRange,
          selection: deleteSelection,
          composing: TextRange.empty,
        ),
      );
    }
  }

  @override
  void insertContent(KeyboardInsertedContent content) {
    assert(
      contentInsertionConfiguration?.allowedMimeTypes
              .contains(content.mimeType) ??
          false,
    );
    contentInsertionConfiguration?.onContentInserted.call(content);
  }

  void _updateComposing(TextEditingDelta delta) {
    if (delta is TextEditingDeltaNonTextUpdate) {
      composingTextRange = delta.composing;
    } else {
      composingTextRange = composingTextRange != null &&
              composingTextRange!.start != -1 &&
              delta.composing.end != -1
          ? TextRange(
              start: composingTextRange!.start,
              end: delta.composing.end,
            )
          : delta.composing;
    }

    // solve the issue where the Chinese IME doesn't continue deleting after the input content has been deleted.
    if (PlatformExtension.isMacOS &&
        (composingTextRange?.isCollapsed ?? false)) {
      composingTextRange = TextRange.empty;
    }
  }
}

const String _whitespace = ' ';
const int _len = _whitespace.length;

extension on TextEditingValue {
  bool isValid() {
    if (selection.baseOffset < 0 ||
        selection.extentOffset < 0 ||
        selection.baseOffset > text.length ||
        selection.extentOffset > text.length) {
      return false;
    }

    return true;
  }

  // The IME will not report the backspace button if the cursor is at the beginning of the text.
  // Therefore, we need to add a transparent symbol at the start to ensure that we can capture the backspace event.
  TextEditingValue format() {
    final text = _whitespace + this.text;
    final selection = this.selection >> _len;

    TextRange composing = this.composing >> _len;
    final textLength = text.length;

    // check invalid composing
    if (composing.start > textLength || composing.end > textLength) {
      composing = TextRange.empty;
    }

    return TextEditingValue(
      text: text,
      selection: selection,
      composing: composing,
    );
  }

  TextEditingValue unformat() {
    return TextEditingValue(
      text: text << _len,
      selection: selection << _len,
      composing: composing << _len,
    );
  }
}

extension on TextEditingDelta {
  TextEditingDelta format() {
    if (this is TextEditingDeltaInsertion) {
      return (this as TextEditingDeltaInsertion).format();
    } else if (this is TextEditingDeltaDeletion) {
      return (this as TextEditingDeltaDeletion).format();
    } else if (this is TextEditingDeltaReplacement) {
      return (this as TextEditingDeltaReplacement).format();
    } else if (this is TextEditingDeltaNonTextUpdate) {
      return (this as TextEditingDeltaNonTextUpdate).format();
    }
    throw UnimplementedError();
  }
}

extension TextEditingDeltaInsertionExtension on TextEditingDeltaInsertion {
  TextEditingDeltaInsertion format() {
    final startWithSpace = oldText.startsWith(_whitespace);

    return TextEditingDeltaInsertion(
      oldText: startWithSpace ? oldText << _len : oldText,
      textInserted: textInserted,
      insertionOffset:
          startWithSpace ? insertionOffset - _len : insertionOffset,
      selection: startWithSpace ? selection << _len : selection,
      composing: startWithSpace ? composing << _len : composing,
    );
  }
}

extension on TextEditingDeltaDeletion {
  TextEditingDeltaDeletion format() => TextEditingDeltaDeletion(
        oldText: oldText << _len,
        deletedRange: deletedRange << _len,
        selection: selection << _len,
        composing: composing << _len,
      );
}

extension on TextEditingDeltaReplacement {
  TextEditingDeltaReplacement format() => TextEditingDeltaReplacement(
        oldText: oldText << _len,
        replacementText: replacementText,
        replacedRange: replacedRange << _len,
        selection: selection << _len,
        composing: composing << _len,
      );
}

extension on TextEditingDeltaNonTextUpdate {
  TextEditingDeltaNonTextUpdate format() => TextEditingDeltaNonTextUpdate(
        oldText: oldText << _len,
        selection: selection << _len,
        composing: composing << _len,
      );
}

extension on TextSelection {
  TextSelection operator <<(int shiftAmount) => shift(-shiftAmount);

  TextSelection operator >>(int shiftAmount) => shift(shiftAmount);

  TextSelection shift(int shiftAmount) => TextSelection(
        baseOffset: max(0, baseOffset + shiftAmount),
        extentOffset: max(0, extentOffset + shiftAmount),
      );
}

extension on TextRange {
  TextRange operator <<(int shiftAmount) => shift(-shiftAmount);

  TextRange operator >>(int shiftAmount) => shift(shiftAmount);

  TextRange shift(int shiftAmount) => !isValid
      ? this
      : TextRange(
          start: max(0, start + shiftAmount),
          end: max(0, end + shiftAmount),
        );

  /// Maps this composing range from [oldText], the text the IME last saw, onto
  /// [newText]: kept when only text after it changed, shifted when only text
  /// before it changed, cleared when text changed on both sides of it or the
  /// composed text itself changed.
  TextRange mapTo(String? oldText, String newText) {
    if (oldText == null || oldText == newText || !isValid || !isNormalized) {
      return this;
    }
    if (end > oldText.length) {
      return TextRange.empty;
    }
    if (newText.startsWith(oldText.substring(0, end))) {
      return this;
    }
    if (newText.endsWith(oldText.substring(start))) {
      return shift(newText.length - oldText.length);
    }

    return TextRange.empty;
  }

  /// Empty when this range reaches the placeholder or past [length].
  TextRange clampTo(int length) =>
      isValid && (start < _len || start > length || end > length)
          ? TextRange.empty
          : this;
}

extension on String {
  String operator <<(int shiftAmount) => shift(shiftAmount);

  String shift(int shiftAmount) {
    if (shiftAmount > length) {
      return '';
    }

    return substring(shiftAmount);
  }
}
