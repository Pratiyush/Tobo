import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:german_words/ads/ads_service.dart';
import 'package:german_words/app.dart';
import 'package:german_words/content/content_client.dart';
import 'package:german_words/content/content_source.dart';
import 'package:german_words/content/network_info.dart';
import 'package:german_words/data/word_repository.dart';
import 'package:german_words/games/gender_rules.dart';
import 'package:german_words/l10n/l10n_ext.dart';
import 'package:german_words/models/word.dart';
import 'package:german_words/providers/feedback_provider.dart';
import 'package:german_words/providers/preferences_provider.dart';
import 'package:german_words/providers/speech_provider.dart';
import 'package:german_words/providers/words_provider.dart';
import 'package:german_words/services/reminders.dart';
import 'package:german_words/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'c1_fixture.dart';

/// The real deck, read straight from the asset file.
final List<Word> deck = parseWords(File(wordsAsset).readAsStringSync());

/// The C1 fixture's words in Wortschatz's shape (the adult one left out),
/// as a download installs them.
List<Word> c1Words() => [
  for (final row in levelRowsFromCdn(c1Pack['words']! as List))
    Word.fromJson(row),
];

/// Serves a map of path -> bytes and records what was fetched.
class FakeFetcher implements ContentFetcher {
  FakeFetcher(this.files, {this.etag = '"e1"'});

  final Map<String, List<int>> files;
  final String etag;
  final fetched = <String>[];

  @override
  Future<FetchResult> get(Uri url, {String? etag}) async {
    final path = url.path.substring(1);
    fetched.add(path);
    if (etag != null && etag == this.etag && path == 'manifest.json') {
      return FetchResult(304, const [], etag);
    }
    final body = files[path];
    return body == null
        ? const FetchResult(404, [], null)
        : FetchResult(200, body, this.etag);
  }
}

/// Records calls instead of talking to the platform TTS engine.
class FakeSpeechEngine implements SpeechEngine {
  FakeSpeechEngine({this.available = true});

  /// What [isLanguageAvailable] answers; tests may flip it.
  bool available;
  int availabilityChecks = 0;
  final spoken = <String>[];

  @override
  Future<bool> isLanguageAvailable(String locale) async {
    availabilityChecks++;
    return available;
  }

  @override
  Future<void> setLanguage(String locale) async {}

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stop() async {}
}

/// Records clips instead of playing them.
class FakeAudioEngine implements AudioEngine {
  final played = <MediaRef>[];

  @override
  Future<void> play(MediaRef clip) async => played.add(clip);

  @override
  Future<void> stop() async {}
}

/// Every deck word has a clip unless listed in [withoutClips].
class FakeContentSource implements ContentSource {
  FakeContentSource({this.withoutClips = const {}});

  final Set<String> withoutClips;

  @override
  Future<List<Word>> loadWords() async => deck;

  @override
  MediaRef? audioFor(String wordId) => withoutClips.contains(wordId)
      ? null
      : AssetMedia('$audioDir/$wordId.mp3');

  @override
  MediaRef? imageFor(String wordId) => null;
}

/// Records game sounds instead of playing them.
class FakeFeedbackEngine implements FeedbackEngine {
  final played = <GameSound>[];

  @override
  void play(GameSound sound) => played.add(sound);
}

/// A clock tests can move forward.
class TestClock {
  TestClock([DateTime? start]) : now = start ?? DateTime(2026, 10, 17, 9);

  DateTime now;

  DateTime call() => now;
}

Future<ProviderContainer> createContainer({
  Map<String, Object> prefs = const {},
  SpeechEngine? engine,
  AudioEngine? audio,
  ContentSource? content,
  AdsService? ads,
  FeedbackEngine? feedback,
  TestClock? clock,
  NetworkInfo? network,
  Reminders? reminders,
  List<Override> overrides = const [],
  List<Word>? words,
}) async {
  // Tests start past the first-run level question unless they set it.
  SharedPreferences.setMockInitialValues({'onboarded': true, ...prefs});
  final instance = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(instance),
      deckProvider.overrideWithValue(words ?? deck),
      speechEngineProvider.overrideWithValue(engine ?? FakeSpeechEngine()),
      audioEngineProvider.overrideWithValue(audio ?? FakeAudioEngine()),
      contentSourceProvider.overrideWithValue(content ?? FakeContentSource()),
      adsServiceProvider.overrideWithValue(ads ?? NoAdsService()),
      feedbackEngineProvider.overrideWithValue(
        feedback ?? FakeFeedbackEngine(),
      ),
      networkInfoProvider.overrideWithValue(network ?? FakeNetworkInfo()),
      remindersProvider.overrideWithValue(reminders ?? FakeReminders()),
      if (clock != null) clockProvider.overrideWithValue(clock.call),
      ...overrides,
    ],
  );
}

Widget buildApp(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: const GermanWordsApp(),
);

Widget buildScreen(ProviderContainer container, Widget screen) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    );

/// Wi-Fi or mobile data, without the platform plugin.
class FakeNetworkInfo implements NetworkInfo {
  FakeNetworkInfo({this.unmetered = false, this.fails = false});

  final bool unmetered;
  final bool fails;

  @override
  Future<bool> isUnmetered() async {
    // Mirrors ConnectivityNetworkInfo: a failing probe counts as metered.
    if (fails) return false;
    return unmetered;
  }
}

/// The daily reminder, without the notifications plugin.
class FakeReminders implements Reminders {
  FakeReminders({this.grant = true});

  /// Whether the user allows notifications when asked.
  final bool grant;
  var asked = 0;
  var cancels = 0;

  /// Every schedule call, as minutes after midnight.
  final scheduled = <int>[];

  @override
  Future<bool> requestPermission() async {
    asked++;
    return grant;
  }

  @override
  Future<void> schedule(int minutesOfDay, ReminderTexts texts) async {
    scheduled.add(minutesOfDay);
    lastTexts = texts;
  }

  ReminderTexts? lastTexts;

  @override
  Future<void> cancel() async => cancels++;
}

/// The English UI strings, for tests of text rendered outside a widget.
final en = lookupAppLocalizations(const Locale('en'));

/// A grammar hint as the English UI shows it.
String? hintText(GenderHint? hint) =>
    hint == null ? null : genderHintText(en, hint);
