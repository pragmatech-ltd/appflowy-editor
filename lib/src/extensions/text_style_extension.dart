import 'package:appflowy_editor/src/editor/block_component/rich_text/appflowy_inline_decoration_span.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

extension TextSpanExtensions on TextSpan {
  TextSpan copyWith({
    String? text,
    TextStyle? style,
    List<InlineSpan>? children,
    GestureRecognizer? recognizer,
    String? semanticsLabel,
  }) {
    return TextSpan(
      text: text ?? this.text,
      style: style ?? this.style,
      children: children ?? this.children,
      recognizer: recognizer ?? this.recognizer,
      mouseCursor: mouseCursor,
      onEnter: onEnter,
      onExit: onExit,
      semanticsLabel: semanticsLabel ?? this.semanticsLabel,
      semanticsIdentifier: semanticsIdentifier,
      locale: locale,
      spellOut: spellOut,
    );
  }

  /// Combines [other] into the style of this span and of its text
  /// descendants. An [AppFlowyInlineDecorationTextSpan] keeps its own type
  /// and style, so a decoration drawn with an icon font keeps that font, and
  /// only follows the font size of [other] (see
  /// [AppFlowyInlineDecorationTextSpan.resizedFor]).
  TextSpan updateTextStyle(TextStyle? other) {
    if (other == null) {
      return this;
    }
    final self = this;
    if (self is AppFlowyInlineDecorationTextSpan) {
      final fontSize = other.fontSize;

      return fontSize == null ? self : self.resizedFor(fontSize);
    }

    return copyWith(
      style: style?.combine(other),
      children: children?.map((child) {
        if (child is TextSpan) {
          return child.updateTextStyle(other);
        }

        return child;
      }).toList(growable: false),
    );
  }
}

extension TextStyleExtensions on TextStyle {
  TextStyle combine(TextStyle? other) {
    if (other == null) {
      return this;
    }
    if (!other.inherit) {
      return other;
    }

    return copyWith(
      inherit: other.inherit,
      color: other.color,
      backgroundColor: other.backgroundColor,
      fontSize: other.fontSize,
      fontWeight: other.fontWeight,
      fontStyle: other.fontStyle,
      letterSpacing: other.letterSpacing,
      wordSpacing: other.wordSpacing,
      textBaseline: other.textBaseline,
      height: other.height,
      leadingDistribution: other.leadingDistribution,
      locale: other.locale,
      foreground: other.foreground,
      background: other.background,
      shadows: other.shadows,
      fontFeatures: other.fontFeatures,
      fontVariations: other.fontVariations,
      decoration: TextDecoration.combine([
        if (decoration != null) decoration!,
        if (other.decoration != null) other.decoration!,
      ]),
      decorationColor: other.decorationColor,
      decorationStyle: other.decorationStyle,
      decorationThickness: other.decorationThickness,
      debugLabel: other.debugLabel,
      fontFamily:
          (other.fontFamily?.isEmpty ?? true) ? fontFamily : other.fontFamily,
      fontFamilyFallback: other.fontFamilyFallback,
      overflow: other.overflow,
    );
  }
}
