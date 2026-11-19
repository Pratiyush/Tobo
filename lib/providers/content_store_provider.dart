import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../content/content_client.dart';

/// Injected in `main()`: the on-disk store of downloaded content. Null when
/// the CDN client is off (CONTENT_CDN_ENABLED), so nothing downloads.
final contentStoreProvider = Provider<ContentStore?>((ref) => null);
