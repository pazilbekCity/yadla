import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import 'strings.dart';

/// Parsed segment of flashcard text, either plain text or a LaTeX math block.
class FormulaSegment {
  const FormulaSegment({
    required this.text,
    required this.rawText,
    required this.isLatex,
    required this.isDisplay,
  });

  final String text;
  final String rawText;
  final bool isLatex;
  final bool isDisplay;
}

/// Parses [input] into plain-text and LaTeX math (`$...$` / `$$...$$`) segments.
///
/// Escaped `\$` outside math is treated as a literal `$`. Unmatched `$` signs
/// (such as prices like `$50`) are preserved as plain text without throwing.
List<FormulaSegment> parseFormulaSegments(String input) {
  if (input.isEmpty) return const [];

  final segments = <FormulaSegment>[];
  final plain = StringBuffer();
  var i = 0;

  void flushPlain() {
    if (plain.isNotEmpty) {
      final s = plain.toString();
      segments.add(
        FormulaSegment(
          text: s,
          rawText: s,
          isLatex: false,
          isDisplay: false,
        ),
      );
      plain.clear();
    }
  }

  while (i < input.length) {
    // Escaped dollar outside math -> literal '$'
    if (input[i] == r'\' && i + 1 < input.length && input[i + 1] == r'$') {
      plain.write(r'$');
      i += 2;
      continue;
    }

    // Display math: $$...$$
    if (i + 1 < input.length && input[i] == r'$' && input[i + 1] == r'$') {
      final closeIdx = _findClosingDollar(input, i + 2, isDouble: true);
      if (closeIdx != -1) {
        final rawInner = input.substring(i + 2, closeIdx);
        final trimmed = rawInner.trim();
        if (trimmed.isNotEmpty) {
          flushPlain();
          segments.add(
            FormulaSegment(
              text: trimmed,
              rawText: input.substring(i, closeIdx + 2),
              isLatex: true,
              isDisplay: true,
            ),
          );
          i = closeIdx + 2;
          continue;
        }
      }
      plain.write(r'$$');
      i += 2;
      continue;
    }

    // Inline math: $...$
    if (input[i] == r'$') {
      final closeIdx = _findClosingDollar(input, i + 1, isDouble: false);
      if (closeIdx != -1) {
        final rawInner = input.substring(i + 1, closeIdx);
        final trimmed = rawInner.trim();
        if (trimmed.isNotEmpty) {
          flushPlain();
          segments.add(
            FormulaSegment(
              text: trimmed,
              rawText: input.substring(i, closeIdx + 1),
              isLatex: true,
              isDisplay: false,
            ),
          );
          i = closeIdx + 1;
          continue;
        }
      }
      plain.write(r'$');
      i += 1;
      continue;
    }

    plain.write(input[i]);
    i += 1;
  }

  flushPlain();
  return segments;
}

int _findClosingDollar(String input, int start, {required bool isDouble}) {
  var i = start;
  while (i < input.length) {
    if (input[i] == r'\' && i + 1 < input.length) {
      i += 2;
      continue;
    }
    if (isDouble) {
      if (i + 1 < input.length && input[i] == r'$' && input[i + 1] == r'$') {
        return i;
      }
    } else {
      if (input[i] == r'$') {
        // Ignore $$ when scanning for a single closing $
        if (i + 1 < input.length && input[i + 1] == r'$') {
          return -1;
        }
        return i;
      }
    }
    i += 1;
  }
  return -1;
}

/// Renders flashcard text supporting both plain/Unicode text and inline/display
/// LaTeX math (`$...$` and `$$...$$`).
///
/// Uses a zero-overhead standard [Text] widget whenever [text] contains no
/// valid LaTeX blocks so existing plain-text cards render identically.
class FormulaText extends StatelessWidget {
  const FormulaText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  static bool containsLatex(String input) {
    if (!input.contains(r'$')) return false;
    return parseFormulaSegments(input).any((s) => s.isLatex);
  }

  @override
  Widget build(BuildContext context) {
    if (!containsLatex(text)) {
      return Text(
        text,
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );
    }

    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    final segments = parseFormulaSegments(text);
    final spans = <InlineSpan>[];

    for (final seg in segments) {
      if (!seg.isLatex) {
        spans.add(TextSpan(text: seg.text));
      } else {
        Widget mathWidget = Math.tex(
          seg.text,
          mathStyle: seg.isDisplay ? MathStyle.display : MathStyle.text,
          textStyle: effectiveStyle,
          onErrorFallback: (_) => Text(
            seg.rawText,
            style: effectiveStyle,
          ),
        );
        if (seg.isDisplay) {
          mathWidget = SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: mathWidget,
          );
        }
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: mathWidget,
          ),
        );
      }
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}

/// Live preview card shown in the flashcard editor whenever at least one text
/// field contains LaTeX syntax.
class FormulaLivePreviewCard extends StatelessWidget {
  const FormulaLivePreviewCard({
    super.key,
    required this.targetText,
    required this.definitionText,
    required this.associationText,
  });

  final String targetText;
  final String definitionText;
  final String associationText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final items = <({String label, String value})>[
      if (FormulaText.containsLatex(targetText))
        (label: S.fieldTarget, value: targetText.trim()),
      if (FormulaText.containsLatex(definitionText))
        (label: S.fieldDefinition, value: definitionText.trim()),
      if (FormulaText.containsLatex(associationText))
        (label: S.fieldAssociation, value: associationText.trim()),
    ];

    if (items.isEmpty) return const SizedBox.shrink();

    return Card(
      key: const Key('formula-live-preview'),
      elevation: 0,
      color: cs.secondaryContainer.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.functions_rounded, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Text(
                  S.formulaPreviewTitle,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 14),
              Text(
                items[i].label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              FormulaText(
                items[i].value,
                style: theme.textTheme.bodyLarge,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
