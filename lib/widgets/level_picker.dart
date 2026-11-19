import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/level.dart';
import '../providers/level_packs_provider.dart';
import '../providers/words_provider.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'level_badge.dart';
import '../l10n/l10n_ext.dart';

/// "All levels in sequence" or any set of levels. Used by onboarding and
/// Settings; reports every change through [onChanged]. A level that
/// downloads (C1) shows a download row with its size until its words are on
/// the phone, then a choice like the others.
class LevelPicker extends ConsumerStatefulWidget {
  const LevelPicker({super.key, required this.value, required this.onChanged});

  final LevelChoice value;
  final ValueChanged<LevelChoice> onChanged;

  @override
  ConsumerState<LevelPicker> createState() => _LevelPickerState();
}

class _LevelPickerState extends ConsumerState<LevelPicker> {
  @override
  void initState() {
    super.initState();
    // Sizes before any tap (spec §4); quiet offline.
    Future.microtask(() {
      if (mounted) ref.read(levelPacksProvider.notifier).loadSizes();
    });
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final words = ref.watch(wordsProvider);
    final packs = ref.watch(levelPacksProvider);
    int count(Level l) => words.where((w) => w.level == l).length;
    // Bundled levels always; a downloadable one once there is a pack to get
    // or words to choose.
    final levels = [
      for (final level in Level.values)
        if (!level.downloads || packs.containsKey(level) || count(level) > 0)
          level,
    ];
    final theme = Theme.of(context);
    return WhiteCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          ListTile(
            key: const ValueKey('level-sequence'),
            leading: Icon(
              value.sequence
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: AppColors.blueBottom,
            ),
            title: Text(context.l10n.levelAllInSequence),
            subtitle: Text(context.l10n.levelSequenceSub(levelPath(levels))),
            onTap: () => widget.onChanged(const LevelChoice.sequence()),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                context.l10n.levelOrChoose,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: AppColors.inkSoft,
                ),
              ),
            ),
          ),
          for (final level in levels)
            if (packs[level] case final pack?
                when pack.state != PackState.installed)
              _DownloadTile(level: level, pack: pack)
            else
              CheckboxListTile(
                key: ValueKey('level-${level.label}'),
                value: !value.sequence && value.levels.contains(level),
                onChanged: (on) {
                  final current = value.sequence
                      ? <Level>{}
                      : {...value.levels};
                  on == true ? current.add(level) : current.remove(level);
                  widget.onChanged(
                    current.isEmpty
                        ? const LevelChoice.sequence()
                        : LevelChoice.only(current),
                  );
                },
                secondary: LevelBadge(level: level, large: true),
                title: _LevelName(level),
                subtitle: Text(context.l10n.levelWordCount(count(level))),
              ),
        ],
      ),
    );
  }
}

/// One line that shrinks: "Upper intermediate" broke over three lines at
/// 360 dp with large text (BUG-41).
class _LevelName extends StatelessWidget {
  const _LevelName(this.level);

  final Level level;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Text(levelName(context.l10n, level), maxLines: 1),
  );
}

/// A level whose words aren't on the phone yet: its size, and a tap
/// downloads it (the tap is the consent, on any network).
class _DownloadTile extends ConsumerWidget {
  const _DownloadTile({required this.level, required this.pack});

  final Level level;
  final LevelPack pack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final busy = pack.state == PackState.downloading;
    return ListTile(
      key: ValueKey('level-download-${level.label}'),
      leading: LevelBadge(level: level, large: true),
      title: _LevelName(level),
      subtitle: Text(switch (pack.state) {
        PackState.downloading => l.contentDownloading,
        PackState.failed => l.levelDownloadFailed,
        _ when pack.bytes != null =>
          '${l.levelDownload} · ${contentSize(l, pack.bytes!)}',
        _ => l.levelDownload,
      }),
      trailing: busy
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : Icon(
              pack.state == PackState.failed
                  ? Icons.refresh_rounded
                  : Icons.download_rounded,
              color: AppColors.blueBottom,
            ),
      onTap: busy
          ? null
          : () => ref.read(levelPacksProvider.notifier).download(level),
    );
  }
}
