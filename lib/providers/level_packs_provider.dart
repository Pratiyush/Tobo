import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../content/content_client.dart';
import '../content/network_info.dart';
import '../models/level.dart';
import 'content_update_provider.dart';
import 'settings_provider.dart';
import 'words_provider.dart';

enum PackState { missing, downloading, failed, installed }

/// Where a downloadable level stands, and its size once the manifest said.
class LevelPack {
  const LevelPack(this.state, {this.bytes});

  final PackState state;
  final int? bytes;

  LevelPack copyWith({PackState? state, int? bytes}) =>
      LevelPack(state ?? this.state, bytes: bytes ?? this.bytes);
}

extension LevelCode on Level {
  /// The level's key in the CDN manifest, like `c1`.
  String get code => label.toLowerCase();

  /// True for a level that downloads instead of coming with the app.
  bool get downloads => downloadLevels.contains(code);
}

/// The levels that download from the CDN (C1) and where each stands. Empty
/// when the CDN client is off: then there is nothing to download.
class LevelPacksNotifier extends Notifier<Map<Level, LevelPack>> {
  ContentManifest? _manifest;

  @override
  Map<Level, LevelPack> build() {
    final store = ref.watch(contentStoreProvider);
    if (store == null) return const {};
    return {
      for (final level in Level.values)
        if (level.downloads)
          level: LevelPack(
            store.level(level.code) == null
                ? PackState.missing
                : PackState.installed,
          ),
    };
  }

  void _set(Level level, LevelPack pack) => state = {...state, level: pack};

  /// Reads the pack sizes, so the Levels screen shows them before a tap.
  /// Once per app run; offline it stays quiet and the row shows no size.
  Future<void> loadSizes() async {
    if (_manifest != null ||
        state.values.every((p) => p.state == PackState.installed)) {
      return;
    }
    final updater = contentUpdaterFor(ref);
    if (updater == null) return;
    try {
      _manifest = await updater.manifest();
    } on Object catch (error) {
      developer.log('level sizes unavailable: $error', name: 'content');
      return;
    }
    _applySizes();
  }

  void _applySizes() {
    final manifest = _manifest;
    if (manifest == null) return;
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        key: value.copyWith(bytes: manifest.levelWords[key.code]?.bytes),
    };
  }

  /// Downloads [level] (a tap, or Wi-Fi when allowed): hash-checked and
  /// installed in one step, its words in the app at once. False, with the
  /// app unchanged, when it fails; a later call tries again. A [quiet] try
  /// (nobody tapped) leaves no "couldn't download" behind.
  Future<bool> download(Level level, {bool quiet = false}) async {
    final pack = state[level];
    final updater = contentUpdaterFor(ref);
    if (pack == null || updater == null) return false;
    if (pack.state == PackState.installed) return true;
    if (pack.state == PackState.downloading) return false;
    _set(level, pack.copyWith(state: PackState.downloading));
    try {
      final manifest = _manifest ??= await updater.manifest();
      _applySizes();
      await updater.downloadLevel(manifest, level.code);
    } on Object catch (error) {
      developer.log('${level.label} download failed: $error', name: 'content');
      // A fresh manifest next time, in case the pack moved.
      _manifest = null;
      _set(
        level,
        state[level]!.copyWith(state: quiet ? pack.state : PackState.failed),
      );
      return false;
    }
    ref.invalidate(levelWordsProvider);
    _set(level, state[level]!.copyWith(state: PackState.installed));
    return true;
  }

  /// From the daily check: downloads the levels on the learner's path that
  /// are missing, only if they allowed updates on Wi-Fi and are on Wi-Fi.
  Future<void> autoDownload() async {
    final settings = ref.read(settingsProvider);
    if (!settings.autoUpdateOnWifi) return;
    final wanted = [
      for (final MapEntry(:key, :value) in state.entries)
        if (value.state != PackState.installed && settings.levels.includes(key))
          key,
    ];
    if (wanted.isEmpty || !await ref.read(networkInfoProvider).isUnmetered()) {
      return;
    }
    for (final level in wanted) {
      await download(level, quiet: true);
    }
  }
}

final levelPacksProvider =
    NotifierProvider<LevelPacksNotifier, Map<Level, LevelPack>>(
      LevelPacksNotifier.new,
    );
