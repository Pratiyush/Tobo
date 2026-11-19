// C1 (owner, 19 Nov): the level after B2. Its words download from the CDN on
// a tap, or on Wi-Fi when the learner allowed that, and are never bundled.
// Words marked for adults (min_age) stay out: Wortschatz has no age check.
// There are no C1 recordings yet, so the phone's voice reads them; Wortschatz
// shows no word pictures at any level, so every C1 card is text only.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:german_words/content/content_client.dart';
import 'package:german_words/l10n/l10n_ext.dart';
import 'package:german_words/models/level.dart';
import 'package:german_words/models/word.dart';
import 'package:german_words/providers/content_update_provider.dart';
import 'package:german_words/providers/daily_hive_provider.dart';
import 'package:german_words/providers/level_packs_provider.dart';
import 'package:german_words/providers/progress_provider.dart';
import 'package:german_words/providers/settings_provider.dart';
import 'package:german_words/providers/speech_provider.dart';
import 'package:german_words/providers/words_provider.dart';
import 'package:german_words/screens/learn_screen.dart';
import 'package:german_words/screens/settings_screen.dart';

import 'c1_fixture.dart';
import 'helpers.dart';

String _hash(List<int> b) => sha256.convert(b).toString();

final _pack = utf8.encode(jsonEncode(c1Pack));

/// The live pack's size, so the row shows what a learner would see.
const _liveBytes = 1170142;

/// A CDN at content_version 1 (the seed) with a C1 words pack.
FakeFetcher _cdn({bool corrupt = false}) => FakeFetcher({
  'manifest.json': utf8.encode(
    jsonEncode({
      'content_version': 1,
      'min_client': 1,
      'lookup': {'url': 'lookup.json', 'sha256': _hash([]), 'bytes': 0},
      'levels': {
        'c1': {
          'words': {
            'url': 'words/c1.json',
            'sha256': corrupt ? _hash([1]) : _hash(_pack),
            'bytes': _liveBytes,
            'count': 7,
          },
        },
      },
    }),
  ),
  'words/c1.json': _pack,
});

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('c1'));
  tearDown(() => tmp.deleteSync(recursive: true));

  ContentUpdater updater(FakeFetcher fetcher) => ContentUpdater(
    fetcher: fetcher,
    store: ContentStore(tmp),
    wordIds: [for (final w in deck) w.id],
    baseUrl: 'https://cdn.test',
  );

  Future<ProviderContainer> withCdn({
    FakeFetcher? fetcher,
    Map<String, Object> prefs = const {},
    bool unmetered = true,
  }) => createContainer(
    prefs: prefs,
    network: FakeNetworkInfo(unmetered: unmetered),
    overrides: [
      contentStoreProvider.overrideWithValue(ContentStore(tmp)),
      contentFetcherProvider.overrideWithValue(fetcher ?? _cdn()),
    ],
  );

  group('the level', () {
    test('C1 comes after B2 and the sequence runs A1 → C1', () {
      expect(Level.values.last, Level.c1);
      expect(Level.of('C1'), Level.c1);
      expect(const LevelChoice.sequence().active.last, Level.c1);
      expect(LevelChoice.fromPrefs(['C1']).levels, {Level.c1});
      expect(LevelChoice.only({Level.b2, Level.c1}).toPrefs(), ['B2', 'C1']);
      expect(levelPath(Level.values), 'A1 → A2 → B1 → B2 → C1');
    });

    test("word counts group thousands the language's way", () {
      expect(en.levelWordCount(2245), '2,245 words');
      expect(
        lookupAppLocalizations(const Locale('de')).levelWordCount(2245),
        contains('2.245'),
      );
    });

    test('every language names C1, apart from B2', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l = lookupAppLocalizations(locale);
        expect(levelName(l, Level.c1), isNotEmpty, reason: '$locale');
        expect(
          levelName(l, Level.c1),
          isNot(levelName(l, Level.b2)),
          reason: '$locale',
        );
      }
    });
  });

  group('pack rows', () {
    test('adult words stay out; most frequent first, unranked last', () {
      final rows = levelRowsFromCdn(c1Pack['words']! as List);
      final ids = [for (final r in rows) r['id']];
      expect(ids, isNot(contains('de.abschiebung.n')), reason: 'min_age 18');
      expect(ids, [
        'de.eindringling.n', // rank 5013
        'de.abfangen.v', // 7595
        'de.abstoßend.a', // 8581
        'de.allenfalls.a', // 33724
        'de.in-mitleidenschaft-ziehen.a', // unranked, pack order kept
        'de.abgeordnete.n',
      ]);
    });

    test('rows become C1 words, nouns with their article', () {
      final words = c1Words();
      expect(words.every((w) => w.level == Level.c1), isTrue);
      final noun = words.firstWhere((w) => w.id == 'de.abgeordnete.n');
      expect(noun.display, 'der Abgeordnete');
      expect(noun.meaning, 'member of parliament');
    });

    test('the bundled clips have no C1 word (device TTS reads them)', () {
      final manifest = jsonDecode(
        File('assets/audio/de/manifest.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final ids = (manifest['ids'] as List).toSet();
      expect(c1Words().where((w) => ids.contains(w.id)), isEmpty);
    });
  });

  group('content client', () {
    test('the manifest lists C1 apart from the A1–B2 update packs', () async {
      final m = await updater(_cdn()).manifest();
      expect(m.levelWords['c1']?.bytes, _liveBytes);
      expect(m.words.keys, isNot(contains('c1')));
    });

    test('a download is hash-checked and installed in one step', () async {
      final u = updater(_cdn());
      await u.downloadLevel(await u.manifest(), 'c1');
      final installed = ContentStore(tmp).level('c1')!;
      expect(installed.sha256, _hash(_pack));
      expect(installed.words, hasLength(6));
      final files = Directory('${tmp.path}/levels').listSync();
      expect(files.map((f) => f.uri.pathSegments.last), ['c1.json']);
    });

    test('a bad hash installs nothing', () async {
      final u = updater(_cdn(corrupt: true));
      await expectLater(
        u.downloadLevel(await u.manifest(), 'c1'),
        throwsStateError,
      );
      expect(ContentStore(tmp).level('c1'), isNull);
    });

    test('a changed C1 pack is offered as an update and refreshed', () async {
      ContentStore(tmp).installLevel(
        'c1',
        sha256: 'old',
        words: [
          {
            'id': 'de.alt.n',
            'de': 'Alt',
            'pos': 'noun',
            'en': ['old'],
          },
        ],
      );
      final u = updater(_cdn());
      final (check, _) = await u.check();
      expect(check.state, UpdateState.available);
      expect(check.downloadBytes, _liveBytes);
      await u.update(check.manifest!);
      expect(ContentStore(tmp).level('c1')!.sha256, _hash(_pack));
      expect(ContentStore(tmp).version, seedContentVersion);
    });

    test('nothing to do while C1 is current or not downloaded', () async {
      final u = updater(_cdn());
      expect((await u.check()).$1.state, UpdateState.upToDate);
      await u.downloadLevel(await u.manifest(), 'c1');
      expect((await u.check()).$1.state, UpdateState.upToDate);
    });
  });

  group('in the app', () {
    test('without the CDN client there is no C1 to download', () async {
      final c = await createContainer();
      expect(c.read(levelPacksProvider), isEmpty);
      expect(c.read(wordsProvider).where((w) => w.level == Level.c1), isEmpty);
    });

    test('a download adds C1 after B2, without a restart', () async {
      final c = await withCdn();
      expect(c.read(levelPacksProvider)[Level.c1]?.state, PackState.missing);
      expect(c.read(wordsProvider), hasLength(deck.length));

      expect(
        await c.read(levelPacksProvider.notifier).download(Level.c1),
        isTrue,
      );
      expect(c.read(levelPacksProvider)[Level.c1]?.state, PackState.installed);
      expect(c.read(wordsProvider), hasLength(deck.length + 6));
      expect(c.read(wordListsProvider).last.level, Level.c1);
      expect(c.read(activeWordsProvider).last.level, Level.c1);
    });

    test('installed C1 is there at the next launch', () async {
      final u = updater(_cdn());
      await u.downloadLevel(await u.manifest(), 'c1');
      final c = await withCdn();
      expect(c.read(levelPacksProvider)[Level.c1]?.state, PackState.installed);
      expect(c.read(levelWordsProvider), hasLength(6));
    });

    test('a failed download says so, keeps the app working, retries', () async {
      final fetcher = _cdn(corrupt: true);
      final c = await withCdn(fetcher: fetcher);
      final packs = c.read(levelPacksProvider.notifier);
      expect(await packs.download(Level.c1), isFalse);
      expect(c.read(levelPacksProvider)[Level.c1]?.state, PackState.failed);
      expect(c.read(wordsProvider), hasLength(deck.length));

      fetcher.files.addAll(_cdn().files);
      expect(await packs.download(Level.c1), isTrue);
    });

    group('on Wi-Fi without a tap (opt-in, spec §3)', () {
      Future<int> run({
        required bool auto,
        bool unmetered = true,
        List<String>? levels,
      }) async {
        final downloaded = Directory('${tmp.path}/levels');
        if (downloaded.existsSync()) downloaded.deleteSync(recursive: true);
        final c = await withCdn(
          unmetered: unmetered,
          prefs: {
            if (auto) 'settings_auto_update_wifi': true,
            'settings_levels': ?levels,
          },
        );
        await c.read(contentUpdateProvider.notifier).checkDaily();
        return c.read(levelWordsProvider).length;
      }

      test('opted in, on Wi-Fi, C1 on the path: downloaded', () async {
        expect(await run(auto: true), 6);
        expect(await run(auto: true, levels: ['B2', 'C1']), 6);
      });

      test('never on mobile data, never unasked, never off the path', () async {
        expect(await run(auto: true, unmetered: false), 0);
        expect(await run(auto: false), 0);
        expect(await run(auto: true, levels: ['A1']), 0);
      });

      test('a failed try in the background stays quiet', () async {
        final c = await withCdn(
          fetcher: _cdn(corrupt: true),
          prefs: {'settings_auto_update_wifi': true},
        );
        await c.read(contentUpdateProvider.notifier).checkDaily();
        expect(c.read(levelPacksProvider)[Level.c1]?.state, PackState.missing);
      });
    });

    test('an A1–B2 content check still sees only the deck', () async {
      final u = updater(_cdn());
      await u.downloadLevel(await u.manifest(), 'c1');
      final c = await withCdn();
      // The deck alone, so a future A1–B2 update isn't judged against C1.
      expect(c.read(deckProvider), hasLength(deck.length));
      expect(c.read(wordsProvider), hasLength(deck.length + 6));
    });

    test('the Daily Hive never lands on a level with no words', () async {
      final c = await createContainer(
        overrides: [
          levelProgressProvider.overrideWithValue({
            for (final l in Level.values)
              l: l == Level.c1
                  ? (learned: 0, total: 0)
                  : (learned: 50, total: 50),
          }),
        ],
      );
      expect(c.read(dailyHiveProvider).level, Level.b2);
    });

    test(
      'a C1 word without a clip is read by the phone, article and all',
      () async {
        final engine = FakeSpeechEngine();
        final words = c1Words();
        final c = await createContainer(
          engine: engine,
          content: FakeContentSource(
            withoutClips: {for (final w in words) w.id},
          ),
          words: [...deck, ...words],
        );
        final noun = words.firstWhere((w) => w.id == 'de.abgeordnete.n');
        expect(await c.read(speakerProvider).sayWord(noun), isTrue);
        expect(engine.spoken.last, 'der Abgeordnete');
      },
    );
  });

  group('screens', () {
    testWidgets('Levels: C1 shows its size, downloads on a tap, then is a '
        'choice', (tester) async {
      final c = await withCdn();
      await tester.pumpWidget(buildScreen(c, const LevelSettingsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('A1 → A2 → B1 → B2 → C1 · recommended'), findsOneWidget);
      expect(find.text('Download · 1.1 MB'), findsOneWidget);
      expect(find.byKey(const ValueKey('level-C1')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('level-download-C1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('level-C1')), findsOneWidget);
      expect(find.text('6 words'), findsOneWidget);
      expect(c.read(settingsProvider).levels.sequence, isTrue);
      expect(c.read(activeWordsProvider).last.level, Level.c1);
    });

    testWidgets('Levels: a failed download offers a retry', (tester) async {
      final c = await withCdn(fetcher: _cdn(corrupt: true));
      await tester.pumpWidget(buildScreen(c, const LevelSettingsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('level-download-C1')));
      await tester.pumpAndSettle();
      expect(find.text(en.levelDownloadFailed), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Levels without the CDN client: A1–B2 only', (tester) async {
      final c = await createContainer();
      await tester.pumpWidget(buildScreen(c, const LevelSettingsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('A1 → A2 → B1 → B2 · recommended'), findsOneWidget);
      expect(find.text('C1'), findsNothing);
    });

    testWidgets('Home shows C1 progress once there, never "0/0" before', (
      tester,
    ) async {
      final before = await withCdn();
      await tester.pumpWidget(buildApp(before));
      await tester.pumpAndSettle();
      expect(find.text('C1'), findsNothing);

      final after = await createContainer(words: [...deck, ...c1Words()]);
      await tester.pumpWidget(buildApp(after));
      await tester.pumpAndSettle();
      expect(find.text('C1'), findsWidgets);
      expect(find.text('0/6'), findsOneWidget);
    });
  });

  group('BUG-42: the Learn card named the part of speech in English', () {
    Future<void> pumpLearn(
      WidgetTester tester,
      Word word,
      Locale locale,
    ) async {
      final c = await createContainer(words: [...deck, ...c1Words()]);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: LearnScreen(words: [word]),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a fixed expression is a "phrase", not "other"', (
      tester,
    ) async {
      final phrase = Word.fromJson({
        'id': 'de.abstand-nehmen.o',
        'de': 'Abstand nehmen',
        'pos': 'other',
        'en': ['to refrain from'],
        'cefr': 'C1',
      });
      await pumpLearn(tester, phrase, const Locale('en'));
      expect(find.text('phrase'), findsOneWidget);
      expect(find.text('other'), findsNothing);
    });

    testWidgets('in the app language', (tester) async {
      final de = lookupAppLocalizations(const Locale('de'));
      await pumpLearn(tester, c1Words().first, const Locale('de'));
      expect(find.text(posLabel(de, c1Words().first.pos)!), findsOneWidget);
      expect(find.text(c1Words().first.pos), findsNothing);
    });

    test('every part of speech in the decks has a label', () {
      final all = {
        for (final w in deck) w.pos,
        for (final r in c1Pack['words']! as List) (r as Map)['pos'],
        'adverb',
        'preposition',
        'pronoun',
        'conjunction',
      };
      for (final pos in all) {
        expect(posLabel(en, pos as String), isNotNull, reason: pos);
      }
      expect(posLabel(en, 'something-new'), isNull);
    });
  });
}
