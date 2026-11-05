import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/widgets.dart';

/// An inline widget that decorates the text of a node without standing for
/// any of its characters, such as an icon drawn in front of a link title.
///
/// A [TextSpanDecoratorForAttribute] may return this span anywhere in the
/// span tree it builds for a text insert, next to the full text of that
/// insert. Every other span keeps its usual meaning: text consumes one
/// document character per code unit and any other [PlaceholderSpan]
/// (a [WidgetSpan], for example) consumes exactly one document character.
///
/// The paragraph draws this span at one text position of its own, so
/// `AppFlowyRichText` maps between document offsets and paragraph offsets
/// while it measures carets, selections, word boundaries and hit tests:
///
/// * A document offset is drawn before every decoration that sits between it
///   and the next character, so a caret at the start of a decorated link is
///   drawn in front of the decoration and a selection that starts there
///   covers it.
/// * Both sides of a decoration map back to the same document offset, so a
///   hit test anywhere on the decoration returns the document offset in front
///   of it.
///
/// When the spans of an insert do not account for exactly the characters of
/// that insert, the decorations of that insert are not mapped and its
/// offsets fall back to the one-to-one behavior of plain text.
///
/// The paragraph may break a line on either side of any widget, whatever the
/// characters around it. To keep a decoration on the line of the word after
/// it, draw it as text instead, with an [AppFlowyInlineDecorationTextSpan]
/// (an icon font glyph, for example) followed by U+2060 WORD JOINER. Even
/// then, a word longer than the line is broken wherever it must be, which can
/// be right after such a decoration.
class AppFlowyInlineDecorationSpan extends WidgetSpan {
  /// Creates a decoration that draws [child] inline without consuming any
  /// document character.
  const AppFlowyInlineDecorationSpan({
    required super.child,
    super.alignment,
    super.baseline,
    super.style,
  });
}

/// Text that decorates the text of a node without standing for any of its
/// characters: an icon drawn as a glyph of an icon font, or an invisible
/// formatting character that keeps a decoration on the line of the word
/// after it (U+2060 WORD JOINER) or that isolates the direction of a
/// decorated link (U+2066 to U+2069).
///
/// It is mapped like [AppFlowyInlineDecorationSpan]: each of its code units
/// takes a paragraph position and consumes no document character, a
/// document offset is drawn before it, and every paragraph position on it
/// or on either side of it maps back to the same document offset. Unlike a
/// widget, it lets the line breaker and the bidirectional algorithm treat it
/// as the text it is.
///
/// It may handle taps with [recognizer], but it adds nothing to the
/// semantics of the paragraph: no label and no action, so a screen reader
/// only meets the text the decoration stands next to.
///
/// Its letter spacing scales with the paragraph's text scaler, like its font
/// size, so a gap drawn as letter spacing keeps its proportions. When a block
/// restyles its text with a font size (see
/// [TextSpanExtensions.updateTextStyle]), the decoration keeps its own style
/// but follows that font size through [fontSizeRatio] and
/// [letterSpacingRatio].
class AppFlowyInlineDecorationTextSpan extends TextSpan {
  /// Creates paragraph-only [text] drawn with [style].
  const AppFlowyInlineDecorationTextSpan({
    required String super.text,
    super.style,
    super.recognizer,
    super.mouseCursor,
    super.onEnter,
    super.onExit,
    this.fontSizeRatio,
    this.letterSpacingRatio,
  });

  /// The font size of this decoration relative to the font size of the text
  /// around it, or null to keep the font size of [style] whatever the block
  /// draws its text with.
  final double? fontSizeRatio;

  /// The letter spacing of this decoration relative to the font size of the
  /// text around it, or null to keep the letter spacing of [style].
  final double? letterSpacingRatio;

  /// This decoration for text drawn at [fontSize]: [fontSizeRatio] and
  /// [letterSpacingRatio] applied to it, and everything else kept.
  AppFlowyInlineDecorationTextSpan resizedFor(double fontSize) {
    if (fontSizeRatio == null && letterSpacingRatio == null) {
      return this;
    }

    return AppFlowyInlineDecorationTextSpan(
      text: text!,
      style: (style ?? const TextStyle()).copyWith(
        fontSize: fontSizeRatio == null ? null : fontSize * fontSizeRatio!,
        letterSpacing:
            letterSpacingRatio == null ? null : fontSize * letterSpacingRatio!,
      ),
      recognizer: recognizer,
      mouseCursor: mouseCursor,
      onEnter: onEnter,
      onExit: onExit,
      fontSizeRatio: fontSizeRatio,
      letterSpacingRatio: letterSpacingRatio,
    );
  }

  @override
  void build(
    ui.ParagraphBuilder builder, {
    TextScaler textScaler = TextScaler.noScaling,
    List<PlaceholderDimensions>? dimensions,
  }) {
    final letterSpacing = style?.letterSpacing;
    if (letterSpacing == null || textScaler == TextScaler.noScaling) {
      super.build(builder, textScaler: textScaler, dimensions: dimensions);

      return;
    }
    builder
      ..pushStyle(
        style!
            .copyWith(letterSpacing: textScaler.scale(letterSpacing))
            .getTextStyle(textScaler: textScaler),
      )
      ..addText(text!)
      ..pop();
  }

  @override
  void computeSemanticsInformation(
    List<InlineSpanSemanticsInformation> collector, {
    Locale? inheritedLocale,
    bool inheritedSpellOut = false,
  }) {
    collector.add(InlineSpanSemanticsInformation(text!, semanticsLabel: ''));
  }
}

/// Converts between the document offsets of a node's text and the text
/// positions of the paragraph that draws it. The two differ when the text
/// holds inline decorations ([AppFlowyInlineDecorationSpan] and
/// [AppFlowyInlineDecorationTextSpan]).
///
/// The [SelectableMixin] that `AppFlowyRichText` passes to its
/// [AppFlowyTextSpanOverlayBuilder] implements it, so an overlay that reads
/// the rendered paragraph directly can find the paragraph position of a
/// document offset.
abstract interface class AppFlowyRichTextOffsetConverter {
  /// The paragraph position of [documentOffset], before the decorations that
  /// sit between it and the next character.
  int toParagraphOffset(int documentOffset);

  /// The document offset of [paragraphOffset]. Every position on a
  /// decoration or on either side of it maps to the document offset in front
  /// of the decoration.
  int toDocumentOffset(int paragraphOffset);
}
