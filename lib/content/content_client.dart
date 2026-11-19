// Client for the shared german-content CDN (spec: German/docs/content-client.md).
//
// Wortschatz bundles its own seed: the 676 words and their clips, byte-
// identical to CDN content_version 1. Once a day (on app open) it checks the
// manifest. When a newer content_version exists, the learner can update:
// only Wortschatz's words and the clips whose sha256 changed are downloaded,
// every file is sha256-verified, the new version is written to a staging
// directory and switched in atomically. Any failure keeps the old content.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// The CDN client: daily update checks and the C1 download. On since
/// 2026-11-19, when the Wortschatz privacy policy gained its content-downloads
/// section (hub, owner 41A). `--dart-define=CONTENT_CDN_ENABLED=false` builds
/// an app that uses only its bundled seed and makes no content requests.
const contentCdnEnabled = bool.fromEnvironment(
  'CONTENT_CDN_ENABLED',
  defaultValue: true,
);

/// The live CDN. The local `content/tools/serve` mirrors it for tests.
const contentBaseUrl = 'https://german-content.pratiyush1.workers.dev';

/// This client's protocol version, compared with the manifest's min_client.
const contentClientVersion = 1;

/// content_version the bundled seed matches (checked 2026-11-08: all 676
/// words and clips identical to the CDN's).
const seedContentVersion = 1;

/// Levels Wortschatz's words come from.
const contentLevels = ['a1', 'a2', 'b1', 'b2'];

/// Levels that download on request (spec §4) instead of coming with the
/// seed: their words arrive whole from the level's words pack.
const downloadLevels = ['c1'];

/// A file on the CDN: path relative to the base URL, plus its hash and size.
class RemoteFile {
  const RemoteFile(this.url, this.sha256, this.bytes);

  factory RemoteFile.fromJson(Map<String, dynamic> j) =>
      RemoteFile(j['url'] as String, j['sha256'] as String, j['bytes'] as int);

  final String url;
  final String sha256;
  final int bytes;
}

/// The parts of /manifest.json Wortschatz uses.
class ContentManifest {
  const ContentManifest({
    required this.contentVersion,
    required this.minClient,
    required this.lookup,
    required this.words,
    this.levelWords = const {},
  });

  factory ContentManifest.fromJson(Map<String, dynamic> j) {
    final levels = j['levels'] as Map<String, dynamic>;
    return ContentManifest(
      contentVersion: j['content_version'] as int,
      minClient: j['min_client'] as int,
      lookup: RemoteFile.fromJson(j['lookup'] as Map<String, dynamic>),
      words: {
        for (final level in contentLevels)
          if (levels[level] case final Map<String, dynamic> l)
            level: RemoteFile.fromJson(l['words'] as Map<String, dynamic>),
      },
      levelWords: {
        for (final level in downloadLevels)
          if (levels[level] case {'words': final Map<String, dynamic> w})
            level: RemoteFile.fromJson(w),
      },
    );
  }

  final int contentVersion;
  final int minClient;
  final RemoteFile lookup;
  final Map<String, RemoteFile> words;

  /// Words packs of the [downloadLevels], keyed like `c1`.
  final Map<String, RemoteFile> levelWords;

  bool get appTooOld => minClient > contentClientVersion;
}

/// True when [remote] is newer than what is installed.
bool isNewerContent(int remote, int installed) => remote > installed;

bool sha256Matches(List<int> bytes, String expected) =>
    sha256.convert(bytes).toString() == expected.toLowerCase();

/// Converts a CDN words-pack row into Wortschatz's word row (the same shape
/// tool/import_lernle.dart writes).
Map<String, Object?> wordRowFromCdn(Map<String, dynamic> r) {
  final examples = (r['examples'] as List?) ?? const [];
  final first = examples.isEmpty
      ? const <String, dynamic>{}
      : examples.first as Map<String, dynamic>;
  final plural = r['plural'] as String?;
  return {
    'id': r['id'],
    'de': r['lemma'],
    'pos': r['pos'],
    if (r['article'] != null) 'gender': r['article'],
    if (plural != null && plural.isNotEmpty) 'plural': plural,
    'en': (r['translations'] as Map<String, dynamic>)['en'],
    if (first['de'] != null) 'exDe': first['de'],
    if (first['en'] != null) 'exEn': first['en'],
    'cefr': r['cefr'],
  };
}

/// Wortschatz rows of a downloaded level's pack: most frequent first (words
/// without a rank last, in pack order), and without words marked for adults
/// (`min_age`): Wortschatz has no age check.
List<Map<String, Object?>> levelRowsFromCdn(List<dynamic> rows) {
  final kept = [
    for (final (i, r) in rows.cast<Map<String, dynamic>>().indexed)
      if (((r['min_age'] as num?) ?? 0) <= 0) (i, r),
  ];
  int rank((int, Map<String, dynamic>) e) =>
      (e.$2['freq_rank'] as num?)?.toInt() ?? 1 << 40;
  kept.sort((a, b) {
    final byRank = rank(a).compareTo(rank(b));
    return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
  });
  return [for (final (_, r) in kept) wordRowFromCdn(r)];
}

/// Clips to download: Wortschatz's ids whose CDN hash differs from the
/// installed one. Ids the CDN doesn't know keep their installed clip.
Map<String, RemoteFile> clipsToFetch(
  Map<String, dynamic> lookupClips,
  Iterable<String> ids,
  Map<String, String> installedHashes,
) => {
  for (final id in ids)
    if (lookupClips[id] case final Map<String, dynamic> c
        when c['sha256'] != installedHashes[id])
      id: RemoteFile.fromJson(c),
};

/// Result of a GET: status, body, ETag.
class FetchResult {
  const FetchResult(this.status, this.body, this.etag);

  final int status;
  final List<int> body;
  final String? etag;
}

/// Network access, faked in tests.
abstract class ContentFetcher {
  Future<FetchResult> get(Uri url, {String? etag});
}

class HttpContentFetcher implements ContentFetcher {
  HttpContentFetcher({
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
    this.backoff = const Duration(seconds: 2),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  /// Wait before retry n is n × [backoff].
  final Duration backoff;

  /// Tries per request: mobile networks drop and stall, so a dropped
  /// connection, a stalled request or a busy edge (502/503/504) is retried
  /// twice before an update gives up and rolls back (BUG-36).
  static const attempts = 3;

  static bool _transient(Object e) =>
      e is TimeoutException ||
      e is SocketException ||
      e is http.ClientException;

  @override
  Future<FetchResult> get(Uri url, {String? etag}) async {
    for (var attempt = 1; ; attempt++) {
      try {
        // No identifiers beyond what HTTP needs; no cookies, no analytics.
        final response = await _client
            .get(url, headers: {'If-None-Match': ?etag})
            .timeout(timeout);
        final busy = const {502, 503, 504}.contains(response.statusCode);
        if (busy && attempt < attempts) {
          await Future<void>.delayed(backoff * attempt);
          continue;
        }
        return FetchResult(
          response.statusCode,
          response.bodyBytes,
          response.headers['etag'],
        );
      } catch (e) {
        if (!_transient(e) || attempt >= attempts) rethrow;
        await Future<void>.delayed(backoff * attempt);
      }
    }
  }
}

/// Installed content on disk: `root/vN/words.json`, `root/vN/clips.json`
/// and `root/vN/audio/ID.mp3`, plus `root/installed.json` naming the live
/// version N. Downloaded levels live apart, in `root/levels/<level>.json`, so
/// a content update never drops them.
class ContentStore {
  ContentStore(this.root);

  final Directory root;

  File get _pointer => File('${root.path}/installed.json');

  /// The installed version, or [seedContentVersion] when only the seed exists.
  int get version {
    try {
      final j = jsonDecode(_pointer.readAsStringSync()) as Map<String, dynamic>;
      return j['version'] as int;
    } on Object {
      return seedContentVersion;
    }
  }

  Directory get _live => Directory('${root.path}/v$version');

  /// Words of the installed version, or null to use the bundled seed.
  List<dynamic>? get words {
    final f = File('${_live.path}/words.json');
    if (version <= seedContentVersion || !f.existsSync()) return null;
    try {
      return jsonDecode(f.readAsStringSync()) as List<dynamic>;
    } on Object {
      return null;
    }
  }

  /// sha256 of every installed (downloaded) clip, keyed by word id.
  Map<String, String> get clipHashes {
    final f = File('${_live.path}/clips.json');
    if (!f.existsSync()) return const {};
    return (jsonDecode(f.readAsStringSync()) as Map<String, dynamic>)
        .cast<String, String>();
  }

  /// Path of a downloaded clip for [id], or null to use the bundled one.
  String? clipPath(String id) {
    if (version <= seedContentVersion) return null;
    final f = File('${_live.path}/audio/$id.mp3');
    return f.existsSync() ? f.path : null;
  }

  File _levelFile(String level) => File('${root.path}/levels/$level.json');

  /// A downloaded level: its pack's sha256 and Wortschatz word rows, or null
  /// when it isn't downloaded (or the file is unreadable).
  ({String sha256, List<dynamic> words})? level(String level) {
    try {
      final j = jsonDecode(
        _levelFile(level).readAsStringSync(),
      ) as Map<String, dynamic>;
      return (sha256: j['sha256'] as String, words: j['words'] as List);
    } on Object {
      return null;
    }
  }

  /// Writes [level] atomically: a temp file, then a rename over the old one.
  void installLevel(
    String level, {
    required String sha256,
    required List<Map<String, Object?>> words,
  }) {
    final target = _levelFile(level);
    target.parent.createSync(recursive: true);
    final tmp = File('${target.path}.tmp');
    try {
      tmp.writeAsStringSync(
        jsonEncode({'sha256': sha256, 'words': words}),
        flush: true,
      );
      tmp.renameSync(target.path);
    } on Object {
      if (tmp.existsSync()) tmp.deleteSync();
      rethrow;
    }
  }

  /// Writes [version] atomically: everything goes to a staging directory,
  /// then the pointer file is replaced by a rename. Clips not in [newClips]
  /// are carried over from the current version. On any error the staging
  /// directory is removed and the current version stays live.
  Future<void> install({
    required int version,
    required List<Map<String, Object?>> words,
    required Map<String, List<int>> newClips,
    required Map<String, String> clipHashes,
  }) async {
    final staging = Directory('${root.path}/staging-v$version');
    try {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      Directory('${staging.path}/audio').createSync(recursive: true);
      File('${staging.path}/words.json').writeAsStringSync(jsonEncode(words));
      final previous = _live;
      for (final id in clipHashes.keys) {
        final target = File('${staging.path}/audio/$id.mp3');
        if (newClips[id] case final bytes?) {
          target.writeAsBytesSync(bytes, flush: true);
        } else if (File('${previous.path}/audio/$id.mp3') case final old
            when old.existsSync()) {
          old.copySync(target.path);
        }
      }
      File('${staging.path}/clips.json')
          .writeAsStringSync(jsonEncode(clipHashes));
      final live = Directory('${root.path}/v$version');
      if (live.existsSync()) live.deleteSync(recursive: true);
      staging.renameSync(live.path);
      final tmp = File('${_pointer.path}.tmp')
        ..writeAsStringSync(jsonEncode({'version': version}), flush: true);
      tmp.renameSync(_pointer.path);
      // Old versions are no longer referenced.
      for (final dir in root.listSync().whereType<Directory>()) {
        final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (name.startsWith('v') && name != 'v$version') {
          dir.deleteSync(recursive: true);
        }
      }
    } on Object {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      rethrow;
    }
  }
}

enum UpdateState {
  idle,
  checking,
  upToDate,
  available,
  updating,
  updated,
  appTooOld,
  failed,
}

/// What a check found.
class UpdateCheck {
  const UpdateCheck(this.state, {this.manifest, this.downloadBytes = 0});

  final UpdateState state;
  final ContentManifest? manifest;

  /// Approximate size of the update (lookup + words packs; clips are only
  /// known after the lookup is fetched).
  final int downloadBytes;
}

/// Checks the manifest and applies updates for Wortschatz's word ids.
class ContentUpdater {
  ContentUpdater({
    required this.fetcher,
    required this.store,
    required this.wordIds,
    this.seedClipHashes = const {},
    this.baseUrl = contentBaseUrl,
  });

  final ContentFetcher fetcher;
  final ContentStore store;
  final List<String> wordIds;

  /// Hashes of the bundled clips, so an update only fetches changed ones.
  final Map<String, String> seedClipHashes;
  final String baseUrl;

  Map<String, String> get _installedHashes =>
      store.version > seedContentVersion ? store.clipHashes : seedClipHashes;

  Uri _url(String path) => Uri.parse('$baseUrl/$path');

  /// Fetches /manifest.json ([etag] makes it a cheap 304 when unchanged).
  Future<(UpdateCheck, String?)> check({String? etag}) async {
    final r = await fetcher.get(_url('manifest.json'), etag: etag);
    if (r.status == 304) return (const UpdateCheck(UpdateState.upToDate), etag);
    if (r.status != 200) throw HttpException('manifest ${r.status}');
    final manifest = ContentManifest.fromJson(
      jsonDecode(utf8.decode(r.body)) as Map<String, dynamic>,
    );
    if (manifest.appTooOld) {
      return (UpdateCheck(UpdateState.appTooOld, manifest: manifest), r.etag);
    }
    final newer = isNewerContent(manifest.contentVersion, store.version);
    final stale = staleLevels(manifest);
    if (!newer && stale.isEmpty) {
      return (UpdateCheck(UpdateState.upToDate, manifest: manifest), r.etag);
    }
    final bytes =
        (newer
            ? manifest.lookup.bytes +
                  manifest.words.values.fold<int>(0, (sum, f) => sum + f.bytes)
            : 0) +
        stale.values.fold<int>(0, (sum, f) => sum + f.bytes);
    return (
      UpdateCheck(
        UpdateState.available,
        manifest: manifest,
        downloadBytes: bytes,
      ),
      r.etag,
    );
  }

  /// The manifest without an ETag: a level download needs its file list.
  Future<ContentManifest> manifest() async {
    final r = await fetcher.get(_url('manifest.json'));
    if (r.status != 200) throw HttpException('manifest ${r.status}');
    return ContentManifest.fromJson(
      jsonDecode(utf8.decode(r.body)) as Map<String, dynamic>,
    );
  }

  /// Downloaded levels whose pack changed on the CDN.
  Map<String, RemoteFile> staleLevels(ContentManifest manifest) => {
    for (final MapEntry(:key, :value) in manifest.levelWords.entries)
      if (store.level(key) case final installed?
          when installed.sha256 != value.sha256)
        key: value,
  };

  /// Downloads, verifies and installs [level]'s words. Throws when the CDN
  /// has no such pack, the hash is wrong or no word is left; whatever was
  /// installed before stays.
  Future<void> downloadLevel(ContentManifest manifest, String level) async {
    final file = manifest.levelWords[level];
    if (file == null) throw StateError('no $level pack on the CDN');
    final pack =
        jsonDecode(utf8.decode(await _verified(file))) as Map<String, dynamic>;
    final words = levelRowsFromCdn(pack['words'] as List);
    if (words.isEmpty) throw StateError('the $level pack has no words');
    store.installLevel(level, sha256: file.sha256, words: words);
  }

  Future<List<int>> _verified(RemoteFile file) async {
    final r = await fetcher.get(_url(file.url));
    if (r.status != 200) throw HttpException('${file.url} ${r.status}');
    if (!sha256Matches(r.body, file.sha256)) {
      throw StateError('sha256 mismatch for ${file.url}');
    }
    return r.body;
  }

  /// Downloads, verifies and installs [manifest]'s version, then refreshes
  /// downloaded levels whose pack changed. Throws on any failure, leaving
  /// the content that wasn't replaced yet untouched.
  Future<void> update(ContentManifest manifest) async {
    if (isNewerContent(manifest.contentVersion, store.version)) {
      await _updateSeed(manifest);
    }
    for (final level in staleLevels(manifest).keys) {
      await downloadLevel(manifest, level);
    }
  }

  Future<void> _updateSeed(ContentManifest manifest) async {
    final lookup = jsonDecode(
      utf8.decode(await _verified(manifest.lookup)),
    ) as Map<String, dynamic>;
    final rows = <String, Map<String, dynamic>>{};
    for (final file in manifest.words.values) {
      final pack = jsonDecode(
        utf8.decode(await _verified(file)),
      ) as Map<String, dynamic>;
      for (final r in pack['words'] as List) {
        final row = r as Map<String, dynamic>;
        rows[row['id'] as String] = row;
      }
    }
    // Keep Wortschatz's own deck order (most frequent first).
    final words = [
      for (final id in wordIds)
        if (rows[id] case final row?) wordRowFromCdn(row),
    ];
    if (words.length < wordIds.length * 0.9) {
      throw StateError('update covers only ${words.length} words');
    }
    final clips = lookup['clips'] as Map<String, dynamic>;
    final installed = _installedHashes;
    final fetch = clipsToFetch(clips, wordIds, installed);
    final newClips = {
      for (final MapEntry(:key, :value) in fetch.entries)
        key: await _verified(value),
    };
    await store.install(
      version: manifest.contentVersion,
      words: words,
      newClips: newClips,
      clipHashes: {
        ...installed,
        for (final MapEntry(:key, :value) in fetch.entries) key: value.sha256,
      },
    );
  }
}
