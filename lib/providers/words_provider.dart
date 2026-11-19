import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../content/content_client.dart';
import '../data/word_repository.dart';
import '../models/word.dart';
import 'content_store_provider.dart';
import 'settings_provider.dart';

/// The A1–B2 deck, most frequent first: the bundled [wordsAsset] or its
/// CDN update. Loaded in `main()` and injected with `overrideWithValue`.
final deckProvider = Provider<List<Word>>(
  (ref) => throw UnimplementedError(
    'deckProvider must be overridden in ProviderScope',
  ),
);

/// Words of the levels downloaded from the CDN (C1, most frequent first),
/// read from the content store. Empty without the CDN client or before a
/// download; invalidated after one, so the words show without a restart.
final levelWordsProvider = Provider<List<Word>>((ref) {
  final store = ref.watch(contentStoreProvider);
  if (store == null) return const [];
  final words = <Word>[];
  for (final level in downloadLevels) {
    final pack = store.level(level);
    if (pack == null) continue;
    try {
      words.addAll([
        for (final row in pack.words)
          Word.fromJson(row as Map<String, dynamic>),
      ]);
    } on Object catch (error) {
      developer.log('$level words unreadable: $error', name: 'content');
    }
  }
  return words;
});

/// Every word: the deck, then the downloaded levels.
final wordsProvider = Provider<List<Word>>((ref) {
  final deck = ref.watch(deckProvider);
  final downloaded = ref.watch(levelWordsProvider);
  if (downloaded.isEmpty) return deck;
  final ids = {for (final w in deck) w.id};
  return [
    ...deck,
    for (final w in downloaded)
      if (!ids.contains(w.id)) w,
  ];
});

/// The words of the learner's chosen levels: A1 first, then A2, B1, B2, C1;
/// most frequent first within a level. Word lists and all games draw from
/// it. Progress stays keyed by word id, so changing levels loses nothing.
final activeWordsProvider = Provider<List<Word>>((ref) {
  final choice = ref.watch(settingsProvider.select((s) => s.levels));
  final words = ref.watch(wordsProvider);
  return [
    for (final level in choice.active)
      for (final w in words)
        if (w.level == level) w,
  ];
});

final wordListsProvider = Provider<List<WordList>>(
  (ref) => chunkByLevel(ref.watch(activeWordsProvider)),
);

final wordsByIdProvider = Provider<Map<String, Word>>(
  (ref) => {for (final w in ref.watch(wordsProvider)) w.id: w},
);

/// Nouns only, for gender hints.
final nounsProvider = Provider<List<Word>>(
  (ref) => [
    for (final w in ref.watch(wordsProvider))
      if (w.isNoun) w,
  ],
);
