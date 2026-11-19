// C1 on a real device against the live CDN: Settings → Levels shows the C1
// row with its size, a tap downloads and hash-checks the words pack, C1
// becomes a choice and its words get their own lists after B2, and a C1
// word (no recording yet) is read by the phone's German voice.
//
//   flutter test integration_test/c1_e2e_test.dart -d <device> \
//     --dart-define=CONTENT_CDN_ENABLED=true
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:german_words/app.dart';
import 'package:german_words/content/content_client.dart';
import 'package:german_words/content/content_source.dart';
import 'package:german_words/models/level.dart';
import 'package:german_words/providers/content_update_provider.dart';
import 'package:german_words/providers/level_packs_provider.dart';
import 'package:german_words/providers/preferences_provider.dart';
import 'package:german_words/providers/speech_provider.dart';
import 'package:german_words/providers/words_provider.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // Holds a screen long enough for `adb exec-out screencap` to catch it.
  Future<void> hold(WidgetTester tester) =>
      tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 6)));

  testWidgets('C1 downloads on a tap and is read by the phone', (tester) async {
    final support = await getApplicationSupportDirectory();
    final root = Directory('${support.path}/c1-e2e');
    if (root.existsSync()) root.deleteSync(recursive: true);
    addTearDown(() => root.deleteSync(recursive: true));
    final store = ContentStore(root);
    final content = UpdatableContentSource(store);
    final deck = await content.loadWords();
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await prefs.setBool('onboarded', true);
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        contentSourceProvider.overrideWithValue(content),
        contentStoreProvider.overrideWithValue(store),
        deckProvider.overrideWithValue(deck),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const GermanWordsApp()),
    );
    await tester.pumpAndSettle();

    Future<void> waitFor(bool Function() done, String what) async {
      for (var i = 0; i < 300 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue, reason: what);
    }

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-levels')));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('level-download-C1'));
    await tester.scrollUntilVisible(row, 200);
    // The size comes from the live manifest before any tap.
    await waitFor(
      () => find.textContaining('Download · ').evaluate().isNotEmpty,
      'C1 size shown',
    );
    await hold(tester);

    await tester.tap(row);
    await waitFor(
      () => c.read(levelPacksProvider)[Level.c1]?.state == PackState.installed,
      'C1 installed',
    );
    await tester.pumpAndSettle();
    final c1 = c.read(levelWordsProvider);
    // 2,305 on the CDN minus the 60 marked for adults.
    expect(c1.length, greaterThan(2000));
    expect(c1.every((w) => w.level == Level.c1), isTrue);
    expect(store.level('c1')!.words, hasLength(c1.length));
    expect(find.byKey(const ValueKey('level-C1')), findsOneWidget);
    await hold(tester);

    // In the sequence, C1 follows B2 with its own lists.
    expect(c.read(wordListsProvider).last.level, Level.c1);
    expect(c.read(activeWordsProvider).last.level, Level.c1);

    // No C1 recordings yet: the phone's German voice says it.
    final word = c1.first;
    expect(content.audioFor(word.id), isNull);
    bool? spoken;
    await tester.runAsync(
      () async => spoken = await c.read(speakerProvider).sayWord(word),
    );
    expect(spoken, isTrue, reason: 'device has a German TTS voice');
  }, skip: !contentCdnEnabled);
}
