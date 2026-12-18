import 'package:flutter/material.dart';

import 'strings.dart';

/// Tracks whether the cursor inside [beforeCursor] is currently inside an open
/// `$ ... $` or `$$ ... $$` math block.
bool isCursorInsideLatex(String beforeCursor) {
  var inInline = false;
  var inDisplay = false;
  var i = 0;
  while (i < beforeCursor.length) {
    if (beforeCursor[i] == r'\' && i + 1 < beforeCursor.length) {
      i += 2;
      continue;
    }
    if (i + 1 < beforeCursor.length &&
        beforeCursor[i] == r'$' &&
        beforeCursor[i + 1] == r'$') {
      if (!inInline) {
        inDisplay = !inDisplay;
        i += 2;
        continue;
      }
    }
    if (beforeCursor[i] == r'$') {
      if (!inDisplay) {
        inInline = !inInline;
      }
    }
    i += 1;
  }
  return inInline || inDisplay;
}

/// Pure helper that inserts [snippet] at the current selection of [current].
///
/// When [isLatex] is true:
/// - If [snippet] is `$$` (the `$...$` wrapper), wraps any non-empty selection
///   or inserts `$$` with the cursor placed between the two `$` signs.
/// - Otherwise wraps [snippet] in `$...$` only when the cursor is not already
///   inside an open `$...$` block, and shifts the cursor left by
///   [cursorBackOffset] so the user can immediately type inside `{}`.
TextEditingValue insertFormulaSnippet(
  TextEditingValue current,
  String snippet, {
  bool isLatex = false,
  int cursorBackOffset = 0,
}) {
  final text = current.text;
  final sel = current.selection;
  final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
  final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;

  final before = text.substring(0, start);
  final selected = text.substring(start, end);
  final after = text.substring(end);

  late final String inserted;
  late final int cursorOffset;

  if (isLatex) {
    if (snippet == r'$$') {
      if (selected.isNotEmpty) {
        inserted = '\$$selected\$';
        cursorOffset = start + inserted.length;
      } else {
        inserted = r'$$';
        cursorOffset = start + 1;
      }
    } else if (isCursorInsideLatex(before)) {
      inserted = snippet;
      cursorOffset = start + snippet.length - cursorBackOffset;
    } else {
      inserted = '\$$snippet\$';
      // 1 char for leading '$' before snippet
      cursorOffset = start + 1 + snippet.length - cursorBackOffset;
    }
  } else {
    inserted = snippet;
    cursorOffset = start + snippet.length - cursorBackOffset;
  }

  final nextText = '$before$inserted$after';
  final clampedOffset = cursorOffset.clamp(0, nextText.length);
  return TextEditingValue(
    text: nextText,
    selection: TextSelection.collapsed(offset: clampedOffset),
  );
}

class _SymbolItem {
  const _SymbolItem({
    required this.label,
    required this.snippet,
    this.isLatex = false,
    this.cursorBackOffset = 0,
  });

  final String label;
  final String snippet;
  final bool isLatex;
  final int cursorBackOffset;
}

/// Hybrid toolbar offering quick Unicode chips for Chemistry & Math plus
/// structured LaTeX builder snippets.
class FormulaToolbar extends StatefulWidget {
  const FormulaToolbar({
    super.key,
    required this.onInsert,
    required this.activeFieldLabel,
  });

  final void Function(
    String snippet, {
    bool isLatex,
    int cursorBackOffset,
  }) onInsert;
  final String activeFieldLabel;

  @override
  State<FormulaToolbar> createState() => _FormulaToolbarState();
}

class _FormulaToolbarState extends State<FormulaToolbar> {
  int _tabIndex = 0;

  static const _chemistrySymbols = <_SymbolItem>[
    _SymbolItem(label: '₀', snippet: '₀'),
    _SymbolItem(label: '₁', snippet: '₁'),
    _SymbolItem(label: '₂', snippet: '₂'),
    _SymbolItem(label: '₃', snippet: '₃'),
    _SymbolItem(label: '₄', snippet: '₄'),
    _SymbolItem(label: '₅', snippet: '₅'),
    _SymbolItem(label: '₆', snippet: '₆'),
    _SymbolItem(label: '₇', snippet: '₇'),
    _SymbolItem(label: '₈', snippet: '₈'),
    _SymbolItem(label: '₉', snippet: '₉'),
    _SymbolItem(label: '⁺', snippet: '⁺'),
    _SymbolItem(label: '⁻', snippet: '⁻'),
    _SymbolItem(label: '²⁺', snippet: '²⁺'),
    _SymbolItem(label: '³⁺', snippet: '³⁺'),
    _SymbolItem(label: '²⁻', snippet: '²⁻'),
    _SymbolItem(label: '→', snippet: '→'),
    _SymbolItem(label: '⇌', snippet: '⇌'),
    _SymbolItem(label: '↑', snippet: '↑'),
    _SymbolItem(label: '↓', snippet: '↓'),
    _SymbolItem(label: 'Δ', snippet: 'Δ'),
  ];

  static const _mathSymbols = <_SymbolItem>[
    _SymbolItem(label: '⁰', snippet: '⁰'),
    _SymbolItem(label: '¹', snippet: '¹'),
    _SymbolItem(label: '²', snippet: '²'),
    _SymbolItem(label: '³', snippet: '³'),
    _SymbolItem(label: '⁴', snippet: '⁴'),
    _SymbolItem(label: '⁵', snippet: '⁵'),
    _SymbolItem(label: '⁶', snippet: '⁶'),
    _SymbolItem(label: '⁷', snippet: '⁷'),
    _SymbolItem(label: '⁸', snippet: '⁸'),
    _SymbolItem(label: '⁹', snippet: '⁹'),
    _SymbolItem(label: 'ⁿ', snippet: 'ⁿ'),
    _SymbolItem(label: '√', snippet: '√'),
    _SymbolItem(label: '∛', snippet: '∛'),
    _SymbolItem(label: 'π', snippet: 'π'),
    _SymbolItem(label: '∞', snippet: '∞'),
    _SymbolItem(label: '±', snippet: '±'),
    _SymbolItem(label: '≠', snippet: '≠'),
    _SymbolItem(label: '≤', snippet: '≤'),
    _SymbolItem(label: '≥', snippet: '≥'),
    _SymbolItem(label: '≈', snippet: '≈'),
    _SymbolItem(label: '×', snippet: '×'),
    _SymbolItem(label: '÷', snippet: '÷'),
    _SymbolItem(label: '°', snippet: '°'),
    _SymbolItem(label: 'α', snippet: 'α'),
    _SymbolItem(label: 'β', snippet: 'β'),
    _SymbolItem(label: 'γ', snippet: 'γ'),
    _SymbolItem(label: 'Σ', snippet: 'Σ'),
  ];

  static const _latexSnippets = <_SymbolItem>[
    _SymbolItem(
      label: 'a/b',
      snippet: r'\frac{}{}',
      isLatex: true,
      cursorBackOffset: 3,
    ),
    _SymbolItem(
      label: '√x',
      snippet: r'\sqrt{}',
      isLatex: true,
      cursorBackOffset: 1,
    ),
    _SymbolItem(
      label: 'xⁿ',
      snippet: r'x^{}',
      isLatex: true,
      cursorBackOffset: 1,
    ),
    _SymbolItem(
      label: 'xₙ',
      snippet: r'x_{}',
      isLatex: true,
      cursorBackOffset: 1,
    ),
    _SymbolItem(
      label: 'H₂O',
      snippet: r'\text{H}_{2}\text{O}',
      isLatex: true,
    ),
    _SymbolItem(
      label: '→',
      snippet: r'\rightarrow ',
      isLatex: true,
    ),
    _SymbolItem(
      label: '⇌',
      snippet: r'\rightleftharpoons ',
      isLatex: true,
    ),
    _SymbolItem(
      label: '∫',
      snippet: r'\int_{a}^{b} ',
      isLatex: true,
    ),
    _SymbolItem(
      label: '∑',
      snippet: r'\sum_{i=1}^{n} ',
      isLatex: true,
    ),
    _SymbolItem(
      label: '±',
      snippet: r'\pm ',
      isLatex: true,
    ),
    _SymbolItem(
      label: r'$...$',
      snippet: r'$$',
      isLatex: true,
    ),
  ];

  List<_SymbolItem> get _activeItems => switch (_tabIndex) {
        0 => _chemistrySymbols,
        1 => _mathSymbols,
        _ => _latexSnippets,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final items = _activeItems;

    return Container(
      key: const Key('formula-toolbar'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _TabChip(
                      key: const Key('formula-tab-chemistry'),
                      label: S.formulaTabChemistry,
                      selected: _tabIndex == 0,
                      onTap: () => setState(() => _tabIndex = 0),
                    ),
                    _TabChip(
                      key: const Key('formula-tab-math'),
                      label: S.formulaTabMath,
                      selected: _tabIndex == 1,
                      onTap: () => setState(() => _tabIndex = 1),
                    ),
                    _TabChip(
                      key: const Key('formula-tab-latex'),
                      label: S.formulaTabLatex,
                      selected: _tabIndex == 2,
                      onTap: () => setState(() => _tabIndex = 2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  S.formulaInsertInto(widget.activeFieldLabel),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final item in items)
                Material(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: Key('formula-btn-${item.label}'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => widget.onInsert(
                      item.snippet,
                      isLatex: item.isLatex,
                      cursorBackOffset: item.cursorBackOffset,
                    ),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 34, minHeight: 32),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Text(
                          item.label,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
      ),
    );
  }
}
