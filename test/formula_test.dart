import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yadla/data/database/app_database.dart';
import 'package:yadla/ui/app_scope.dart';
import 'package:yadla/ui/flashcard_editor_screen.dart';
import 'package:yadla/ui/flashcard_preview_screen.dart';
import 'package:yadla/ui/formula_text.dart';
import 'package:yadla/ui/formula_toolbar.dart';
import 'package:yadla/ui/strings.dart';
import 'package:yadla/ui/study_session_screen.dart';

void main() {
  sqfliteFfiInit();

  group('Formula parser and snippet insertion', () {
    test('parseFormulaSegments handles plain, Unicode, inline, display, escaped and unmatched \$',
        () {
      expect(FormulaText.containsLatex('H₂SO₄ + 2NaOH → Na₂SO₄ + 2H₂O'), isFalse);
      expect(FormulaText.containsLatex(r'Price \$100 and $50'), isFalse);

      final escaped = parseFormulaSegments(r'Price is \$100');
      expect(escaped, hasLength(1));
      expect(escaped.single.isLatex, isFalse);
      expect(escaped.single.text, r'Price is $100');

      final inline = parseFormulaSegments(
          r'Kvadrat teńleme: $ax^2 + bx + c = 0$ hám $D = b^2 - 4ac$');
      expect(inline, hasLength(4));
      expect(inline[0].isLatex, isFalse);
      expect(inline[1].isLatex, isTrue);
      expect(inline[1].isDisplay, isFalse);
      expect(inline[1].text, r'ax^2 + bx + c = 0');
      expect(inline[2].isLatex, isFalse);
      expect(inline[3].isLatex, isTrue);
      expect(inline[3].text, r'D = b^2 - 4ac');

      final display = parseFormulaSegments(r'Formula: $$\frac{a}{b}$$');
      expect(display, hasLength(2));
      expect(display[1].isLatex, isTrue);
      expect(display[1].isDisplay, isTrue);
      expect(display[1].text, r'\frac{a}{b}');
    });

    test('insertFormulaSnippet inserts Unicode and smart LaTeX delimiters with cursor placement',
        () {
      // Unicode insertion at cursor
      final u1 = insertFormulaSnippet(
        const TextEditingValue(
          text: 'HO',
          selection: TextSelection.collapsed(offset: 1),
        ),
        '₂',
      );
      expect(u1.text, 'H₂O');
      expect(u1.selection.baseOffset, 2);

      // LaTeX fraction outside $...$ wraps in $...$ and places cursor in numerator {}
      final l1 = insertFormulaSnippet(
        const TextEditingValue(
          text: 'Juwap: ',
          selection: TextSelection.collapsed(offset: 7),
        ),
        r'\frac{}{}',
        isLatex: true,
        cursorBackOffset: 3,
      );
      expect(l1.text, r'Juwap: $\frac{}{}$');
      // Cursor right after '\frac{' (7 + 1 + 6 = 14)
      expect(l1.selection.baseOffset, 14);

      // Inserting another LaTeX snippet inside already open $...$ does not nest $
      final l2 = insertFormulaSnippet(
        TextEditingValue(
          text: r'$\frac{1}{}$',
          selection: const TextSelection.collapsed(offset: 10),
        ),
        r'\sqrt{}',
        isLatex: true,
        cursorBackOffset: 1,
      );
      expect(l2.text, r'$\frac{1}{\sqrt{}}$');
      expect(l2.selection.baseOffset, 16);

      // Wrapper button wraps selected text or creates $$ with cursor inside
      final l3 = insertFormulaSnippet(
        const TextEditingValue(
          text: 'a+b',
          selection: TextSelection(baseOffset: 0, extentOffset: 3),
        ),
        r'$$',
        isLatex: true,
      );
      expect(l3.text, r'$a+b$');
    });
  });

  group('FormulaText widget & full screen integration', () {
    testWidgets('FormulaText fast-paths plain text and renders/fallbacks LaTeX safely',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                FormulaText('H₂O — suw'),
                FormulaText(r'Koeffitsient: $\frac{1}{2}$'),
                FormulaText(r'Qáte LaTeX: $\frac{1}{$'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Plain/Unicode fast-path uses normal Text
      expect(find.text('H₂O — suw'), findsOneWidget);
      // Valid LaTeX renders Math widget without throwing
      expect(find.byType(Math), findsWidgets);
      // Malformed LaTeX falls back cleanly without uncaught exception
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'FlashcardEditorScreen inserts Unicode & LaTeX formulas, shows live preview, and renders on Preview & Study screens',
        (tester) async {
      final db = await AppDatabase.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(() async => db.close());

      final s = await db.subjects.create(name: 'Ximiya hám Matematika');
      final b = await db.books.create(subjectId: s.id, name: '8-klass');
      final t = await db.topics.create(bookId: b.id, name: 'Formulalar');
      final deck = await db.decks.getOrCreateDefaultForTopic(t.id);

      await tester.pumpWidget(
        AppScope(
          database: db,
          child: MaterialApp(
            key: const ValueKey('editor-app'),
            home: FlashcardEditorScreen(deckId: deck.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Type 'H' in target, expand FormulaToolbar, insert '₂' and 'O'
      await tester.enterText(find.byKey(const Key('card-target')), 'H');
      await tester.tap(find.byKey(const Key('toggle-formula-toolbar')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('formula-toolbar')), findsOneWidget);
      await tester.tap(find.byKey(const Key('formula-btn-₂')));
      await tester.pumpAndSettle();

      final targetField =
          tester.widget<TextFormField>(find.byKey(const Key('card-target')));
      expect(targetField.controller!.text, 'H₂');

      // Focus Definition field, switch to LaTeX tab, insert fraction
      await tester.tap(find.byKey(const Key('card-definition')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('formula-tab-latex')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('formula-btn-a/b')));
      await tester.pumpAndSettle();

      // Set complete LaTeX formula into definition and confirm live preview shows
      await tester.enterText(
        find.byKey(const Key('card-definition')),
        r'Formula: $\frac{a}{b}$',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('formula-live-preview')), findsOneWidget);
      expect(find.byType(Math), findsWidgets);

      // Save card
      await tester.tap(find.byKey(const Key('card-save')));
      await tester.pumpAndSettle();

      final savedCards = await db.flashcards.listByDeck(deck.id);
      expect(savedCards, hasLength(1));
      final savedCard = savedCards.single;
      expect(savedCard.targetText, 'H₂');
      expect(savedCard.definitionText, r'Formula: $\frac{a}{b}$');

      // Verify FlashcardPreviewScreen renders both Unicode target & LaTeX definition
      await tester.pumpWidget(
        AppScope(
          database: db,
          child: MaterialApp(
            key: const ValueKey('preview-app'),
            home: FlashcardPreviewScreen(card: savedCard),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('H₂'), findsOneWidget);
      await tester.tap(find.byKey(const Key('toggle-definition')));
      await tester.pumpAndSettle();
      expect(find.byType(Math), findsWidgets);

      // Verify StudySessionScreen renders cleanly
      await tester.pumpWidget(
        AppScope(
          database: db,
          child: MaterialApp(
            key: const ValueKey('study-app'),
            home: StudySessionScreen.forDeck(
              deckId: deck.id,
              deckName: 'Formulalar',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('H₂'), findsOneWidget);
      await tester.tap(find.text(S.showDefinition));
      await tester.pumpAndSettle();
      expect(find.byType(Math), findsWidgets);
    });
  });
}
