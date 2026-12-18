import 'package:yadla/data/database/app_database.dart';
import 'package:yadla/data/models/flashcard.dart';
import 'package:yadla/data/models/review_and_settings.dart';
import 'package:yadla/data/repositories/app_settings_repository.dart';
import 'package:yadla/data/services/preset_catalog_service.dart';
import 'package:yadla/main.dart';
import 'package:yadla/ui/app_scope.dart';
import 'package:yadla/ui/catalog_screens.dart';
import 'package:yadla/ui/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase db;

  setUp(() async {
    db = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('Home shows app title and Karakalpak empty state, can add/edit/delete subject',
      (tester) async {
    await tester.pumpWidget(YadlaApp(openDatabase: () async => db));
    await tester.pumpAndSettle();

    expect(find.text('Yadla'), findsOneWidget);
    expect(find.text(S.subjectsEmpty), findsOneWidget);

    // Open Add Subject dialog and check Karakalpak validation on empty submit
    await tester.tap(find.byKey(const Key('fab-add-subject')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dialog-save')));
    await tester.pumpAndSettle();
    expect(find.text(S.nameRequired), findsOneWidget);

    // Enter valid subject name and description
    await tester.enterText(find.byKey(const Key('field-name')), 'Informatika');
    await tester.enterText(
        find.byKey(const Key('field-description')), '8-klass kursı');
    await tester.tap(find.byKey(const Key('dialog-save')));
    await tester.pumpAndSettle();

    expect(find.text('Informatika'), findsOneWidget);
    expect(find.text('8-klass kursı'), findsOneWidget);

    // Duplicate subject name shows Karakalpak error and keeps dialog open
    await tester.tap(find.byKey(const Key('fab-add-subject')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('field-name')), 'Informatika');
    await tester.tap(find.byKey(const Key('dialog-save')));
    await tester.pumpAndSettle();
    expect(find.text(S.errDuplicate), findsOneWidget);
    await tester.tap(find.text(S.cancel));
    await tester.pumpAndSettle();

    // Edit subject
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('field-name')), 'Informatika 8');
    await tester.tap(find.byKey(const Key('dialog-save')));
    await tester.pumpAndSettle();
    expect(find.text('Informatika 8'), findsOneWidget);

    // Delete subject: cancel keeps it, confirm deletes it
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text(S.confirmDelete('Informatika 8')), findsOneWidget);
    await tester.tap(find.text(S.cancel));
    await tester.pumpAndSettle();
    expect(find.text('Informatika 8'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.delete));
    await tester.pumpAndSettle();
    expect(find.text('Informatika 8'), findsNothing);
    expect(find.text(S.subjectsEmpty), findsOneWidget);
  });

  testWidgets(
      'Deleting a parent with children shows 2-step warning with Karakalpak explanation; cancel keeps it, confirming deletes subtree, and theme toggles Day/Night',
      (tester) async {
    final s = await db.subjects.create(name: 'Tariyx');
    await db.books.create(subjectId: s.id, name: 'Qaraqalpaqstan tariyxı');

    await tester.pumpWidget(YadlaApp(openDatabase: () async => db));
    await tester.pumpAndSettle();

    // Toggle Day -> Night theme and verify persistence in app_settings
    expect(find.byKey(const Key('theme-mode-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme-mode-button')));
    await tester.pumpAndSettle();
    expect(await db.settings.getThemeMode(), 'dark');

    // Step 1: tap delete -> first confirmation dialog -> tap Óshiriw
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.delete));
    await tester.pumpAndSettle();

    // Step 2: 2nd warning dialog appears (not deleted immediately!)
    expect(find.text(S.deleteBlocked('Tariyx')), findsOneWidget);
    expect(find.byKey(const Key('confirm-cascade-delete')), findsOneWidget);

    // Cancel keeps the subject and its books intact
    await tester.tap(find.text(S.cancel));
    await tester.pumpAndSettle();
    expect(find.text('Tariyx'), findsOneWidget);
    expect(await db.subjects.getAll(), hasLength(1));

    // Confirming the 2nd dialog deletes the subject and its subtree
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.delete));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-cascade-delete')));
    await tester.pumpAndSettle();

    expect(find.text('Tariyx'), findsNothing);
    expect(await db.subjects.getAll(), isEmpty);
  });

  testWidgets(
      'Shortened hierarchy navigation Subject -> Book (with year & cover) -> Topic -> Flashcards CRUD, Preview, and Study buttons',
      (tester) async {
    await tester.pumpWidget(YadlaApp(openDatabase: () async => db));
    await tester.pumpAndSettle();

    // 1. Add Subject
    await tester.tap(find.byKey(const Key('fab-add-subject')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('field-name')), 'Informatics');
    await tester.tap(find.byKey(const Key('dialog-save')));
    await tester.pumpAndSettle();

    // Subject row has its own ▶ Study button
    final createdSubject = (await db.subjects.getAll()).single;
    expect(find.byKey(Key('study-subject-${createdSubject.id}')), findsOneWidget);

    // Navigate to Books
    await tester.tap(find.text('Informatics'));
    await tester.pumpAndSettle();
    expect(find.text(S.booksEmpty), findsOneWidget);

    // 2. Add Book with publication year
    await tester.tap(find.byKey(const Key('fab-add-book')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('field-name')), 'Grade 8');
    await tester.enterText(find.byKey(const Key('field-book-year')), '2024');
    await tester.tap(find.byKey(const Key('dialog-save')));
    await tester.pumpAndSettle();

    // Book row displays cover placeholder, separate year badge, and ▶ Study button
    final createdBook = (await db.books.listBySubject(createdSubject.id)).single;
    expect(find.byKey(Key('book-cover-${createdBook.id}')), findsOneWidget);
    expect(find.byKey(Key('book-year-badge-${createdBook.id}')), findsOneWidget);
    expect(find.text(S.bookYearBadge(2024)), findsOneWidget);
    expect(find.byKey(Key('study-book-${createdBook.id}')), findsOneWidget);

    // Navigate to Topics
    await tester.tap(find.text('Grade 8'));
    await tester.pumpAndSettle();
    expect(find.text(S.topicsEmpty), findsOneWidget);
    expect(find.byKey(const Key('study-book-button')), findsOneWidget);

    // 3. Add Topic
    await tester.tap(find.byKey(const Key('fab-add-topic')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('field-name')), 'MS Word');
    await tester.tap(find.byKey(const Key('dialog-save')));
    await tester.pumpAndSettle();

    final createdTopic = (await db.topics.listByBook(createdBook.id)).single;
    expect(find.byKey(Key('study-topic-${createdTopic.id}')), findsOneWidget);

    // 4. Tapping Topic opens Flashcards directly (no intermediate Deck screen!)
    await tester.tap(find.text('MS Word'));
    await tester.pumpAndSettle();
    expect(find.text(S.cardCount(0)), findsOneWidget);
    expect(find.text(S.flashcardsEmpty), findsOneWidget);

    // 5. Open Flashcard Editor & test validation
    await tester.tap(find.byKey(const Key('fab-add-flashcard')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('card-save')));
    await tester.pumpAndSettle();
    expect(find.text(S.targetRequired), findsOneWidget);

    // Fill flashcard fields with imagePlacement = both
    await tester.enterText(find.byKey(const Key('card-target')), 'Ribbon');
    await tester.enterText(
        find.byKey(const Key('card-association')), 'Lenta panel');
    await tester.enterText(
        find.byKey(const Key('card-definition')), 'Buyrıqlar paneli');
    await tester.enterText(
        find.byKey(const Key('card-image')), 'images/ribbon.png');
    await tester.tap(find.text(S.placementBoth));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('card-save')));
    await tester.pumpAndSettle();

    // DeckScreen updated with count 1 and card listed
    expect(find.text(S.cardCount(1)), findsOneWidget);
    expect(find.text('Ribbon'), findsOneWidget);
    expect(find.text('Buyrıqlar paneli'), findsOneWidget);

    // 6. Preview card (imagePlacement = both)
    await tester.tap(find.text('Ribbon'));
    await tester.pumpAndSettle();
    expect(find.text(S.previewTitle), findsOneWidget);
    expect(find.text('Ribbon'), findsOneWidget);
    expect(find.byKey(const Key('image-placeholder-front')), findsOneWidget);
    expect(find.byKey(const Key('definition-card')), findsNothing);

    // Association is 3rd and collapsible (closed initially, opens on tap)
    expect(find.text('Lenta panel'), findsNothing);
    await tester.tap(find.byKey(const Key('toggle-association')));
    await tester.pumpAndSettle();
    expect(find.text('Lenta panel'), findsOneWidget);

    // Reveal definition & back image placeholder
    await tester.tap(find.byKey(const Key('toggle-definition')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('definition-card')), findsOneWidget);
    expect(find.text('Buyrıqlar paneli'), findsOneWidget);
    expect(find.byKey(const Key('image-placeholder-back')), findsOneWidget);

    // Go back to Flashcards screen and edit card to placement = back
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.placementBack));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('card-save')));
    await tester.pumpAndSettle();

    // Verify in DB and in Preview that front placeholder is gone and back is shown
    final cards = await db.flashcards.listByTopic(createdTopic.id);
    expect(cards.single.imagePlacement, ImagePlacement.back);

    await tester.tap(find.text('Ribbon'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('image-placeholder-front')), findsNothing);
    await tester.tap(find.byKey(const Key('toggle-definition')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('image-placeholder-back')), findsOneWidget);
  });

  testWidgets(
      'Add Subject dialog offers 1. Preset Google Sheets download (Informatika with Col G Assosaciya) and 2. Create from 0',
      (tester) async {
    const sampleTemalarCsv = '''
Klass,Tema atı
7-klass,5-sabaq Hújjetke Header hám Footer maydanların qosıw
10-klass,15-sabaq Tarmaq kompyuterleri
''';
    var currentJuwaplarCsv = '''
Klass,Tema,Gilt sóz,Anıqlama / Túsinik,Sáne,,Assosaciya
10-klass,15-sabaq Tarmaq kompyuterleri,Server,Klient qurılması paydalanıw múmkin bolǵan resurslardı támiynlewshi tarmaq kompyuteri,11.11.2026 10:05:35,, Bas kompyuter
7-klass,5-sabaq Hújjetke Header hám Footer maydanların qosıw,Header,Hújjettiń joqarǵı bólimindegi maydan,19,16.11.2026 14:49:18,
''';

    const sampleReklamaCsv = '''
Reklama,Tekst,Baylanıs
«Bilim» oqıw orayı,Matematika hám Informatika DTM kursları,@bilim_nokis
''';

    final mockPresetService = PresetCatalogService(
      fetchText: (uri) async {
        final u = uri.toString();
        if (u.contains('sheet=Reklama')) return sampleReklamaCsv;
        if (u.contains('gid=0') || u.contains('sheet=P')) {
          return sampleTemalarCsv;
        }
        return currentJuwaplarCsv;
      },
    );

    await tester.pumpWidget(
      AppScope(
        database: db,
        child: MaterialApp(
          home: SubjectsScreen(presetCatalogService: mockPresetService),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open "+ Pán qosıw" dialog -> both Option 1 and Option 2 are shown
    await tester.tap(find.byKey(const Key('fab-add-subject')));
    await tester.pumpAndSettle();
    expect(find.text(S.addSubjectFromDatabase), findsOneWidget);
    expect(find.text(S.addSubjectFromScratch), findsOneWidget);
    expect(find.byKey(const Key('preset-subject-informatika')), findsOneWidget);

    // Tap Option 1: download Informatika from preset database
    await tester.tap(find.byKey(const Key('preset-subject-informatika')));
    await tester.pumpAndSettle();

    // Verify Subject, Books, Topics, and Flashcards (with and without Col G Assosaciya) are imported
    final subjects = await db.subjects.getAll();
    expect(subjects, hasLength(1));
    expect(subjects.single.name, 'Informatika');

    final books = await db.books.listBySubject(subjects.single.id);
    expect(books.map((b) => b.name).toSet(), {'7-klass', '10-klass'});

    final allCards = await db.flashcards.listBySubject(subjects.single.id);
    expect(allCards, hasLength(2));
    final serverCard =
        allCards.firstWhere((c) => c.targetText == 'Server');
    final headerCard =
        allCards.firstWhere((c) => c.targetText == 'Header');
    expect(serverCard.associationText, 'Bas kompyuter');
    expect(serverCard.pageNumber, isNull); // timestamp in Col E is ignored
    expect(headerCard.associationText, isNull);
    expect(headerCard.pageNumber, '19'); // page number in Col E is captured

    // Simulate user deleting 7-klass book (cascade) and sheet updating Server's page & Header's association
    final book7 = books.firstWhere((b) => b.name == '7-klass');
    await db.books.delete(book7.id, cascade: true);
    currentJuwaplarCsv = '''
Klass,Tema,Gilt sóz,Anıqlama / Túsinik,Sáne,,Assosaciya
10-klass,15-sabaq Tarmaq kompyuterleri,Server,Jańalanǵan server anıqlaması,25,11.11.2026 10:05:35,Bas kompyuter
7-klass,5-sabaq Hújjetke Header hám Footer maydanların qosıw,Header,Hújjettiń joqarǵı bólimindegi maydan,19,16.11.2026 14:49:18,Joqarǵı kolontitul
''';

    // Once Informatika is already downloaded, opening "+ Pán qosıw" again hides it
    // and shows only "Jańa pán jaratıw"
    await tester.tap(find.byKey(const Key('fab-add-subject')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('preset-subject-informatika')), findsNothing);
    expect(find.text(S.addSubjectFromScratch), findsOneWidget);
    await tester.tap(find.text(S.cancel));
    await tester.pumpAndSettle();

    // Enter Informatika and tap "Bazadan jańalaw" (sync-preset-subject-button)
    await tester.tap(find.text('Informatika'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sync-preset-subject-button')));
    await tester.pumpAndSettle();

    final booksAfterSync = await db.books.listBySubject(subjects.single.id);
    expect(booksAfterSync.map((b) => b.name).toSet(), {'7-klass', '10-klass'});
    final cardsAfterSync = await db.flashcards.listBySubject(subjects.single.id);
    expect(cardsAfterSync, hasLength(2));
    final updatedServer =
        cardsAfterSync.firstWhere((c) => c.targetText == 'Server');
    final restoredHeader =
        cardsAfterSync.firstWhere((c) => c.targetText == 'Header');
    expect(updatedServer.definitionText, 'Jańalanǵan server anıqlaması');
    expect(updatedServer.pageNumber, '25');
    expect(restoredHeader.associationText, 'Joqarǵı kolontitul');

    // Open 10-klass Book -> tap 🔍 Search button -> search by Gilt sóz ("Serv")
    // and verify the found card displays its textbook page number ("25-bet")
    await tester.tap(find.text('10-klass'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('search-book-cards-button')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('search-cards-field')), 'Serv');
    await tester.pumpAndSettle();
    expect(find.text('Server'), findsOneWidget);
    expect(find.byKey(Key('card-page-badge-${updatedServer.id}')), findsOneWidget);
    expect(find.text(S.bookPageBadge('25')), findsOneWidget);

    // Mark Server as mastered -> Subject (1/2 = 0.5) and 10-klass Book (1/1 = 1.0)
    // render left-to-right green progress fills!
    await db.flashcards.setStatus(updatedServer.id, CardStatus.mastered);
    await tester.pageBack(); // back to TopicsScreen (10-klass)
    await tester.pumpAndSettle();
    await tester.pageBack(); // back to BooksScreen (Informatika)
    await tester.pumpAndSettle();

    final book10 =
        booksAfterSync.firstWhere((b) => b.name == '10-klass');
    final book10ProgressBox = tester.widget<FractionallySizedBox>(
      find.byKey(Key('book-progress-${book10.id}')),
    );
    expect(book10ProgressBox.widthFactor, 1.0);

    await tester.pageBack(); // back to SubjectsScreen
    await tester.pumpAndSettle();
    final subjectProgressBox = tester.widget<FractionallySizedBox>(
      find.byKey(Key('subject-progress-${subjects.single.id}')),
    );
    expect(subjectProgressBox.widthFactor, 0.5);

    // Verify 🔥 Daily Streak (1 day), 📅 Due Today (0 because unseen cards are excluded!), and 📢 Reklama/Daǵaza banner
    expect(find.byKey(const Key('home-streak-badge')), findsOneWidget);
    expect(find.text(S.streakDaysBadge(1)), findsOneWidget);
    expect(find.byKey(const Key('home-due-today-badge')), findsOneWidget);
    expect(find.text(S.dueTodayBadge(0)), findsOneWidget);
    expect(find.byKey(const Key('promo-banner-card')), findsOneWidget);
    expect(find.text('«Bilim» oqıw orayı'), findsOneWidget);

    // Once a card has been reviewed and its due_at has arrived, countDueCards becomes 1
    await db.reviews.add(
      flashcardId: restoredHeader.id,
      rating: ReviewRating.again,
      dueAt: DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
      intervalDays: 0,
    );
    expect(await db.flashcards.countDueCards(), 1);

    // Dismiss promo banner
    await tester.tap(find.byKey(const Key('dismiss-promo-banner')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('promo-banner-card')), findsNothing);
  });

  testWidgets(
      'Fixed-date checkpoints (2027-01-05, 2027-02-05), skip penalties, and 2027-03-01 hard stop with data preservation',
      (tester) async {
    var fakeNow = DateTime.utc(2026, 12, 20, 10, 0);
    final customDb = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
      clock: () => fakeNow,
    );
    addTearDown(() async => customDb.close());

    // Seed a user-created card to verify preservation across expiration.
    final subj = await customDb.subjects.create(name: 'Tariyx');
    final book =
        await customDb.books.create(subjectId: subj.id, name: '7-klass');
    final topic =
        await customDb.topics.create(bookId: book.id, name: '1-tema');
    final deck = await customDb.decks.getOrCreateDefaultForTopic(topic.id);
    await customDb.flashcards.create(
      deckId: deck.id,
      targetText: 'Nókis',
      definitionText: 'Qaraqalpaqstan paytaxtı',
    );

    // 1. Before 2027-01-05 -> active, no prompt shown
    final beforeCp1 = await customDb.settings.evaluateApkAccess();
    expect(beforeCp1.phase, ApkAccessPhase.active);

    // Verify skip penalty progression & 5-minute minimum floor
    expect(ApkAccessState.blockDurationForSkipCount(1),
        const Duration(seconds: 30));
    expect(ApkAccessState.sessionLimitForSkipCount(1),
        const Duration(minutes: 20));
    expect(ApkAccessState.blockDurationForSkipCount(2),
        const Duration(seconds: 60));
    expect(ApkAccessState.sessionLimitForSkipCount(2),
        const Duration(minutes: 15));
    expect(ApkAccessState.blockDurationForSkipCount(3),
        const Duration(seconds: 90));
    expect(ApkAccessState.sessionLimitForSkipCount(3),
        const Duration(minutes: 10));
    expect(ApkAccessState.blockDurationForSkipCount(4),
        const Duration(seconds: 120));
    expect(ApkAccessState.sessionLimitForSkipCount(4),
        const Duration(minutes: 5));
    expect(ApkAccessState.blockDurationForSkipCount(5),
        const Duration(seconds: 150));
    expect(ApkAccessState.sessionLimitForSkipCount(5),
        const Duration(minutes: 5));

    // 2. On 2027-01-05 -> Checkpoint 1 prompt appears
    fakeNow = DateTime.utc(2027, 1, 5, 0, 0);
    await tester.pumpWidget(YadlaApp(openDatabase: () async => customDb));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('checkpoint-prompt-dialog')), findsOneWidget);
    expect(find.text(S.checkpointTitle(1)), findsOneWidget);

    // Wrong key shows validation error
    await tester.enterText(
        find.byKey(const Key('checkpoint-key-field')), 'YDL-000');
    await tester.tap(find.byKey(const Key('checkpoint-confirm-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('checkpoint-key-error')), findsOneWidget);

    // 1st Skip -> 30s blocking countdown notice -> auto-dismiss -> 20m session
    await tester.tap(find.byKey(const Key('checkpoint-skip-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('checkpoint-skip-notice')), findsOneWidget);
    expect(find.byKey(const Key('checkpoint-prompt-dialog')), findsNothing);
    expect(find.text(S.skipNoticeAutoClose(30)), findsOneWidget);

    // Advance 30 seconds tick-by-tick; notice auto-dismisses when hitting 0
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
    expect(find.byKey(const Key('checkpoint-skip-notice')), findsNothing);
    expect(find.byKey(const Key('checkpoint-prompt-dialog')), findsNothing);
    expect(find.text('Tariyx'), findsOneWidget);

    // Advance 20 minutes -> session expires and Checkpoint 1 re-prompts
    fakeNow = fakeNow.add(const Duration(minutes: 20));
    await tester.pump(const Duration(minutes: 20));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('checkpoint-prompt-dialog')), findsOneWidget);

    // Enter Checkpoint 1 key (case-insensitive) -> unlocks through 2027-02-04
    await tester.enterText(
        find.byKey(const Key('checkpoint-key-field')), 'ydl-7k4');
    await tester.tap(find.byKey(const Key('checkpoint-confirm-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('checkpoint-prompt-dialog')), findsNothing);

    fakeNow = DateTime.utc(2027, 2, 4, 23, 59);
    expect((await customDb.settings.evaluateApkAccess()).phase,
        ApkAccessPhase.active);

    // 3. On 2027-02-05 -> Checkpoint 2 required; Key 1 is rejected; Key 2 unlocks
    fakeNow = DateTime.utc(2027, 2, 5, 0, 0);
    final cp2State = await customDb.settings.evaluateApkAccess();
    expect(cp2State.phase, ApkAccessPhase.checkpoint2Required);
    expect(await customDb.settings.submitCheckpointKey(2, 'YDL-7K4'), isFalse);
    expect(await customDb.settings.submitCheckpointKey(2, 'YDL-9M2'), isTrue);
    expect((await customDb.settings.evaluateApkAccess()).phase,
        ApkAccessPhase.active);

    // 4. On 2027-03-01 -> Hard expiration even when checkpoints unlocked; cards preserved
    fakeNow = DateTime.utc(2027, 3, 1, 0, 0);
    expect((await customDb.settings.evaluateApkAccess()).phase,
        ApkAccessPhase.hardExpired);

    // Rolling device clock backwards does not bypass hard expiration
    fakeNow = DateTime.utc(2026, 12, 20, 10, 0);
    expect((await customDb.settings.evaluateApkAccess()).phase,
        ApkAccessPhase.hardExpired);

    // Brand-new DB (simulating uninstall + reinstall) on 2027-03-01 is still expired
    final reinstallNow = DateTime.utc(2027, 3, 1, 12, 0);
    final freshDb = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
      clock: () => reinstallNow,
    );
    addTearDown(() async => freshDb.close());
    expect((await freshDb.settings.evaluateApkAccess()).phase,
        ApkAccessPhase.hardExpired);

    // Verify user-created flashcards are still safely preserved in SQLite
    expect(await customDb.flashcards.listAll(), hasLength(1));

    // UI shows ExpiredVersionScreen with data-preservation note
    await tester.pumpWidget(
      YadlaApp(
        key: const ValueKey('expired-relaunch'),
        openDatabase: () async => customDb,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expired-version-screen')), findsOneWidget);
    expect(find.byKey(const Key('expired-data-safe-note')), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
  });

  testWidgets(
      'Network time override catches backdated device clock and blocks app on hard expiration',
      (tester) async {
    final backdatedClock = DateTime.utc(2026, 12, 20, 10, 0);
    final customDb = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
      clock: () => backdatedClock,
    );
    addTearDown(() async => customDb.close());

    await tester.pumpWidget(
      YadlaApp(
        openDatabase: () async => customDb,
        fetchNetworkTime: () async => DateTime.utc(2027, 3, 2, 12, 0),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('expired-version-screen')), findsOneWidget);
  });

  testWidgets('Quick Add card from Home, Subject, and Book screens, Home nav button, and Move card to another topic',
      (tester) async {
    await tester.pumpWidget(YadlaApp(openDatabase: () async => db));
    await tester.pumpAndSettle();

    // 1. On empty Home screen, tap "+ Tez karta" (on the right of "+ Pán")
    final addSubjectPos = tester.getCenter(find.byKey(const Key('fab-add-subject')));
    final quickAddPos = tester.getCenter(find.byKey(const Key('fab-quick-add-card')));
    expect(addSubjectPos.dx, lessThan(quickAddPos.dx));

    await tester.tap(find.byKey(const Key('fab-quick-add-card')));
    await tester.pumpAndSettle();

    // Auto-creates "Tez jazbalar ➔ Ulıwma ➔ Tez jazbalar" destination
    expect(find.byKey(const Key('card-destination-selector')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('card-target')), 'Algoritm');
    await tester.enterText(
      find.byKey(const Key('card-definition')),
      'Izbe-iz buyrıqlar toplamı',
    );
    await tester.tap(find.byKey(const Key('card-save')));
    await tester.pumpAndSettle();

    // "Tez jazbalar" subject now appears on Home screen with 1 card
    expect(find.text(S.quickNotesSubjectName), findsOneWidget);

    // 2. Create a second Subject "Tariyx" and tap "+ Karta qosıw" directly from BooksScreen
    await tester.tap(find.byKey(const Key('fab-add-subject')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('field-name')), 'Tariyx');
    await tester.tap(find.byKey(const Key('dialog-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tariyx'));
    await tester.pumpAndSettle();

    // Verify BooksScreen top bar has Home, +Kitap, +Karta, and Search on right; Study at bottom
    expect(find.byKey(const Key('home-nav-button')), findsOneWidget);
    expect(find.byKey(const Key('fab-add-book')), findsOneWidget);
    expect(find.byKey(const Key('add-card-in-subject-button')), findsOneWidget);
    expect(find.byKey(const Key('search-subject-cards-button')), findsOneWidget);
    expect(find.byKey(const Key('study-subject-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('add-card-in-subject-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('card-target')), 'Amir Temur');
    await tester.enterText(find.byKey(const Key('card-definition')), '1336-jıl');
    await tester.tap(find.byKey(const Key('card-save')));
    await tester.pumpAndSettle();

    // Tap Home button to jump straight back to SubjectsScreen
    await tester.tap(find.byKey(const Key('home-nav-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fab-quick-add-card')), findsOneWidget);

    // 3. Open "Tez jazbalar" -> Book -> Topic -> move "Algoritm" card to "Tariyx"
    await tester.tap(find.text(S.quickNotesSubjectName));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.generalDefaultName));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.quickNotesSubjectName));
    await tester.pumpAndSettle();

    final quickCards = await db.flashcards.listAll();
    final algoritmCard =
        quickCards.firstWhere((c) => c.targetText == 'Algoritm');

    await tester.tap(find.byKey(Key('card-status-menu-${algoritmCard.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('move-card-${algoritmCard.id}')));
    await tester.pumpAndSettle();

    // Pick the Tariyx topic in the destination dialog
    final tariyxSubj = (await db.subjects.getAll())
        .firstWhere((s) => s.name == 'Tariyx');
    final tariyxBook = (await db.books.listBySubject(tariyxSubj.id)).single;
    final tariyxTopic = (await db.topics.listByBook(tariyxBook.id)).single;

    await tester.tap(find.byKey(Key('destination-option-${tariyxTopic.id}')));
    await tester.pumpAndSettle();

    // Card is moved out of Tez jazbalar and into Tariyx
    expect(await db.flashcards.listBySubject(tariyxSubj.id), hasLength(2));
  });

  testWidgets(
      'Flashcard editor: 4 destination controls in 1 row, required target and definition, optional association and image',
      (tester) async {
    await tester.pumpWidget(YadlaApp(openDatabase: () async => db));
    await tester.pumpAndSettle();

    // Tap "+ Tez karta"
    await tester.tap(find.byKey(const Key('fab-quick-add-card')));
    await tester.pumpAndSettle();

    // 1. Verify 4 controls in 1 row
    expect(find.byKey(const Key('card-destination-selector')), findsOneWidget);
    expect(find.byKey(const Key('card-select-book')), findsOneWidget);
    expect(find.byKey(const Key('card-select-class')), findsOneWidget);
    expect(find.byKey(const Key('card-select-topic')), findsOneWidget);
    expect(find.byKey(const Key('card-clear-destination')), findsOneWidget);

    // 2. Try saving empty -> target required error
    await tester.tap(find.byKey(const Key('card-save')));
    await tester.pumpAndSettle();
    expect(find.text(S.targetRequired), findsOneWidget);

    // 3. Fill target only -> definition required error
    await tester.enterText(find.byKey(const Key('card-target')), 'Monitor');
    await tester.tap(find.byKey(const Key('card-save')));
    await tester.pumpAndSettle();
    expect(find.text(S.definitionRequired), findsOneWidget);

    // 4. Clear destination via red square button
    await tester.tap(find.byKey(const Key('card-clear-destination')));
    await tester.pumpAndSettle();

    // 5. Fill definition and save with cleared (optional) destination
    await tester.enterText(
      find.byKey(const Key('card-definition')),
      'Maǵlıwmatlardı vizual kórsetiw qurılması',
    );
    await tester.tap(find.byKey(const Key('card-save')));
    await tester.pumpAndSettle();

    // Card is saved successfully into database
    final cards = await db.flashcards.listAll();
    expect(cards.any((c) => c.targetText == 'Monitor'), isTrue);
  });
}
