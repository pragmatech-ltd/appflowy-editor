import 'package:appflowy_editor/src/editor/block_component/rich_text/appflowy_inline_decoration_span.dart';
import 'package:flutter/painting.dart';

/// Maps between the document offsets of a node's delta and the text
/// positions of the paragraph that renders it, when the rendered spans hold
/// [AppFlowyInlineDecorationSpan]s or [AppFlowyInlineDecorationTextSpan]s.
///
/// Text consumes one document character per code unit and any other
/// [PlaceholderSpan] consumes one document character, as in a paragraph
/// without decorations. A decoration takes one paragraph position per code
/// unit or placeholder and consumes no document character.
///
/// * [toParagraph] puts a document offset before the decorations that sit
///   between it and the next character.
/// * [toParagraphAfterDecorations] puts it after them, at the next character.
/// * [toDocument] maps both sides of a decoration to the same document
///   offset.
/// * [decorations] lists the paragraph ranges of the decorations, so that
///   a hit test on a decoration can return its document offset even when
///   bidirectional text puts its neighbors elsewhere.
///
/// Offsets out of range are clamped and shifted one to one, so a stale map
/// never throws.
class AppFlowyInlineOffsetMap {
  AppFlowyInlineOffsetMap._(
    this._paragraphBefore,
    this._paragraphAfter,
    this._document,
    this.decorations,
  );

  /// Builds the map for the spans of a node's text inserts, in order, each
  /// paired with the length of the insert it renders.
  ///
  /// Returns null when no span holds a decoration, so paragraphs without
  /// decorations keep the one-to-one mapping at no cost. An insert whose
  /// spans do not consume exactly its length keeps the one-to-one mapping
  /// inside the insert, clamped to the positions its spans take.
  static AppFlowyInlineOffsetMap? fromInserts(
    List<(InlineSpan span, int length)> inserts,
  ) {
    if (!inserts.any((insert) => containsDecoration(insert.$1))) {
      return null;
    }

    final builder = _AppFlowyInlineOffsetMapBuilder();
    for (final (span, length) in inserts) {
      builder.addInsert(span, length);
    }

    return builder.build();
  }

  /// Whether [span] or any of its descendants is a decoration.
  static bool containsDecoration(InlineSpan span) =>
      !span.visitChildren((child) => !_isDecoration(child));

  static bool _isDecoration(InlineSpan span) =>
      span is AppFlowyInlineDecorationSpan ||
      span is AppFlowyInlineDecorationTextSpan;

  /// The number of paragraph positions [span] takes.
  static int spanParagraphLength(InlineSpan span) {
    var length = 0;
    span.visitChildren((child) {
      length += _segmentOf(child).paragraphLength;

      return true;
    });

    return length;
  }

  final List<int> _paragraphBefore;
  final List<int> _paragraphAfter;
  final List<int> _document;

  /// The paragraph ranges of the mapped decorations, one per decoration span,
  /// in order.
  final List<TextRange> decorations;

  /// The number of paragraph positions the map covers.
  int get paragraphLength => _document.length - 1;

  /// The paragraph position of [documentOffset], before the decorations that
  /// sit between it and the next character.
  int toParagraph(int documentOffset) =>
      _lookUp(_paragraphBefore, documentOffset);

  /// The paragraph position of [documentOffset], after the decorations that
  /// sit between it and the next character.
  int toParagraphAfterDecorations(int documentOffset) =>
      _lookUp(_paragraphAfter, documentOffset);

  /// The document offset of [paragraphOffset]. Both sides of a decoration map
  /// to the document offset in front of it.
  int toDocument(int paragraphOffset) => _lookUp(_document, paragraphOffset);

  /// The paragraph selection of a document [selection]. Each end is put
  /// before the decorations that follow it.
  TextSelection toParagraphSelection(TextSelection selection) =>
      selection.copyWith(
        baseOffset: toParagraph(selection.baseOffset),
        extentOffset: toParagraph(selection.extentOffset),
      );

  /// The document range of a paragraph [range].
  TextRange toDocumentRange(TextRange range) {
    if (!range.isValid) {
      return range;
    }

    return TextRange(
      start: toDocument(range.start),
      end: toDocument(range.end),
    );
  }

  static int _lookUp(List<int> table, int offset) {
    if (offset < 0) {
      return offset;
    }
    final last = table.length - 1;
    if (offset > last) {
      return table[last] + offset - last;
    }

    return table[offset];
  }

  static ({int paragraphLength, int documentLength}) _segmentOf(
    InlineSpan span,
  ) {
    if (span is AppFlowyInlineDecorationSpan) {
      return (paragraphLength: 1, documentLength: 0);
    }
    if (span is AppFlowyInlineDecorationTextSpan) {
      return (paragraphLength: span.text?.length ?? 0, documentLength: 0);
    }
    if (span is PlaceholderSpan) {
      return (paragraphLength: 1, documentLength: 1);
    }
    if (span is TextSpan) {
      final length = span.text?.length ?? 0;

      return (paragraphLength: length, documentLength: length);
    }

    return (paragraphLength: 0, documentLength: 0);
  }
}

class _AppFlowyInlineOffsetMapBuilder {
  final List<int> _paragraphBefore = [0];
  final List<int> _paragraphAfter = [0];
  final List<int> _document = [0];
  final List<TextRange> _decorations = [];

  int get _paragraphOffset => _document.length - 1;

  int get _documentOffset => _paragraphBefore.length - 1;

  void addInsert(InlineSpan span, int length) {
    var documentLength = 0;
    span.visitChildren((child) {
      documentLength +=
          AppFlowyInlineOffsetMap._segmentOf(child).documentLength;

      return true;
    });
    if (documentLength != length) {
      _addMismatchedInsert(
        AppFlowyInlineOffsetMap.spanParagraphLength(span),
        length,
      );

      return;
    }

    span.visitChildren((child) {
      final segment = AppFlowyInlineOffsetMap._segmentOf(child);
      if (AppFlowyInlineOffsetMap._isDecoration(child)) {
        _addDecoration(segment.paragraphLength);
      } else {
        _addCharacters(segment.documentLength);
      }

      return true;
    });
  }

  AppFlowyInlineOffsetMap build() => AppFlowyInlineOffsetMap._(
        List.unmodifiable(_paragraphBefore),
        List.unmodifiable(_paragraphAfter),
        List.unmodifiable(_document),
        List.unmodifiable(_decorations),
      );

  void _addCharacters(int count) {
    for (var i = 0; i < count; i++) {
      final paragraphOffset = _paragraphOffset + 1;
      final documentOffset = _documentOffset + 1;
      _document.add(documentOffset);
      _paragraphBefore.add(paragraphOffset);
      _paragraphAfter.add(paragraphOffset);
    }
  }

  void _addDecoration(int length) {
    if (length == 0) {
      return;
    }
    final start = _paragraphOffset;
    for (var i = 0; i < length; i++) {
      _document.add(_documentOffset);
    }
    _paragraphAfter[_documentOffset] = _paragraphOffset;
    _decorations.add(TextRange(start: start, end: _paragraphOffset));
  }

  void _addMismatchedInsert(int paragraphLength, int documentLength) {
    final paragraphStart = _paragraphOffset;
    final documentStart = _documentOffset;
    for (var i = 1; i <= paragraphLength; i++) {
      _document.add(documentStart + (i < documentLength ? i : documentLength));
    }
    for (var i = 1; i <= documentLength; i++) {
      final paragraphOffset =
          paragraphStart + (i < paragraphLength ? i : paragraphLength);
      _paragraphBefore.add(paragraphOffset);
      _paragraphAfter.add(paragraphOffset);
    }
  }
}
