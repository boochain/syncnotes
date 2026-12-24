import 'dart:async';

import 'package:flutter/material.dart';

import '../calendar/colors.dart';
import '../calendar/countdown.dart';
import '../calendar/dates.dart';
import '../calendar/model.dart';
import '../l10n/strings.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'ui.dart';

const _tabularFigures = <FontFeature>[FontFeature.tabularFigures()];

/// Rebuilds only its direct subtree every second so live countdown digits tick
/// smoothly without re-laying out the calendar month grid.
class LiveCountdownTicker extends StatefulWidget {
  const LiveCountdownTicker({
    super.key,
    required this.builder,
    this.active = true,
  });

  final Widget Function(BuildContext context, DateTime now) builder;
  final bool active;

  @override
  State<LiveCountdownTicker> createState() => _LiveCountdownTickerState();
}

class _LiveCountdownTickerState extends State<LiveCountdownTicker> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant LiveCountdownTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncTimer();
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!widget.active) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}

String _targetCaption(CalendarEntry entry, LiveCountdown live) {
  final dateStr = formatIsoDate(live.target);
  if (entry.allDay) {
    return '$dateStr · ${tr('全天', 'All day')}';
  }
  final hh = live.target.hour.toString().padLeft(2, '0');
  final mm = live.target.minute.toString().padLeft(2, '0');
  return '$dateStr $hh:$mm';
}

/// Compact live preview displayed inside [CalendarEditor] once the countdown
/// toggle is turned on.
class CountdownEditorPreview extends StatelessWidget {
  const CountdownEditorPreview({super.key, required this.entry});

  final CalendarEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final accent = calendarColor(entry.color, entry.role, colors);
    return LiveCountdownTicker(
      builder: (context, now) {
        final live = liveCountdown(entry, now);
        if (live == null) return const SizedBox.shrink();
        return Container(
          key: const Key('calendarCountdownPreview'),
          margin: const EdgeInsets.only(top: Space.s),
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s + 2),
          decoration: BoxDecoration(
            color: colors.fill,
            borderRadius: BorderRadius.circular(Radii.medium),
            border: Border.all(color: colors.separator),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 3,
                height: 26,
                decoration: BoxDecoration(
                  color: live.isPast ? colors.text3 : accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: Space.s + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      live.compactText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.style.copyWith(
                        color: live.isPast ? colors.text2 : colors.text,
                        fontFeatures: _tabularFigures,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _targetCaption(entry, live),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(color: colors.text3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Live countdown section embedded on the Calendar home view (desktop right
/// panel & mobile/narrow bottom panel), aligned strictly with the panel grid.
class CountdownHomeSection extends StatelessWidget {
  const CountdownHomeSection({
    super.key,
    required this.entries,
    required this.onOpen,
    required this.onOpenAll,
  });

  final List<CalendarEntry> entries;
  final void Function(CalendarEntry entry, BuildContext rowCtx) onOpen;
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final colors = AppColors.ofContext(context);
    final shown = entries.take(5).toList();
    return Column(
      key: const Key('calendarHomeCountdowns'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, Space.l, 0, Space.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '${tr('倒计时', 'Countdowns')} · ${entries.length}',
                style: AppText.label.style.copyWith(color: colors.text3),
              ),
              const Spacer(),
              InkWell(
                key: const Key('calendarHomeCountdownsAll'),
                borderRadius: BorderRadius.circular(Radii.extraSmall),
                onTap: onOpenAll,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OpticalText(
                        tr('全部', 'All'),
                        style: AppText.caption.buttonStyle.copyWith(color: colors.accent),
                      ),
                      const SizedBox(width: 1),
                      Icon(AppIcons.chevronRight, size: 13, color: colors.accent),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        LiveCountdownTicker(
          builder: (context, now) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in shown) _HomeCountdownRow(entry: e, now: now, onOpen: onOpen),
            ],
          ),
        ),
      ],
    );
  }
}

class _HomeCountdownRow extends StatelessWidget {
  const _HomeCountdownRow({
    required this.entry,
    required this.now,
    required this.onOpen,
  });

  final CalendarEntry entry;
  final DateTime now;
  final void Function(CalendarEntry entry, BuildContext rowCtx) onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final live = liveCountdown(entry, now);
    if (live == null) return const SizedBox.shrink();
    final accent = calendarColor(entry.color, entry.role, colors);
    return Builder(
      builder: (rowCtx) => InkWell(
        key: Key('homeCountdown-${entry.id}'),
        borderRadius: BorderRadius.circular(Radii.small),
        onTap: () => onOpen(entry, rowCtx),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.xs + 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 18,
                child: Center(
                  child: Container(
                    width: 4,
                    height: 28,
                    decoration: BoxDecoration(
                      color: live.isPast ? colors.text3 : accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Space.s),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.style.copyWith(color: colors.text),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      live.compactText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(
                        color: live.isPast ? colors.text3 : accent,
                        fontWeight: FontWeight.w500,
                        fontFeatures: _tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dedicated full-page Countdown view showing every countdown-enabled schedule
/// and countdown item with adaptive live 月/日/时/分/秒 counters.
class CountdownFullPage extends StatefulWidget {
  const CountdownFullPage({
    super.key,
    required this.entries,
    required this.onOpen,
    this.onCreate,
  });

  final List<CalendarEntry> entries;
  final void Function(CalendarEntry entry, BuildContext rowCtx) onOpen;
  final void Function(BuildContext btnCtx)? onCreate;

  @override
  State<CountdownFullPage> createState() => _CountdownFullPageState();
}

enum _CountdownFilter { all, upcoming, past }

class _CountdownFullPageState extends State<CountdownFullPage> {
  _CountdownFilter _filter = _CountdownFilter.all;

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty) {
      return EmptyState(
        key: const Key('calendarCountdowns'),
        icon: AppIcons.inProgress,
        title: tr('还没有倒计时项目', 'No countdowns yet'),
        message: tr(
          '新建日程并开启「倒计时」，或直接新建倒计时，自动按剩余时间显示月、日、时、分、秒。',
          'Enable Countdown on any schedule or create a new countdown to track remaining time live.',
        ),
        action: widget.onCreate == null
            ? null
            : Builder(
                builder: (btnCtx) => FilledButton.icon(
                  key: const Key('countdownEmptyCreate'),
                  onPressed: () => widget.onCreate!(btnCtx),
                  icon: Icon(AppIcons.add, size: 16),
                  label: Text(tr('新建倒计时', 'New countdown')),
                ),
              ),
        tint: 'calendar',
      );
    }

    final colors = AppColors.ofContext(context);
    final wide = MediaQuery.sizeOf(context).width >= 680;

    return LiveCountdownTicker(
      builder: (context, now) {
        final upcomingList = <CalendarEntry>[];
        final pastList = <CalendarEntry>[];
        for (final e in entries) {
          if (liveCountdown(e, now)?.isPast ?? false) {
            pastList.add(e);
          } else {
            upcomingList.add(e);
          }
        }
        final showFilter = upcomingList.isNotEmpty && pastList.isNotEmpty;
        final activeFilter = showFilter ? _filter : _CountdownFilter.all;
        final visible = switch (activeFilter) {
          _CountdownFilter.upcoming => upcomingList,
          _CountdownFilter.past => pastList,
          _CountdownFilter.all => entries,
        };
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: ListView(
              key: const Key('calendarCountdowns'),
              padding: const EdgeInsets.only(bottom: Space.xxl),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.m),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        pastList.isEmpty
                            ? tr('共 ${upcomingList.length} 项进行中', '${upcomingList.length} upcoming')
                            : tr(
                                '进行中 ${upcomingList.length} 项 · 已过 ${pastList.length} 项',
                                '${upcomingList.length} upcoming · ${pastList.length} elapsed',
                              ),
                        style: AppText.caption.style.copyWith(color: colors.text2),
                      ),
                      const Spacer(),
                      if (showFilter)
                        PillSegmented<_CountdownFilter>(
                          selected: activeFilter,
                          onChanged: (v) => setState(() => _filter = v),
                          segments: [
                            Segment(value: _CountdownFilter.all, label: tr('全部', 'All')),
                            Segment(value: _CountdownFilter.upcoming, label: tr('进行中', 'Upcoming')),
                            Segment(value: _CountdownFilter.past, label: tr('已过', 'Elapsed')),
                          ],
                        ),
                    ],
                  ),
                ),
                for (final e in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.s + 2),
                    child: _CountdownPageCard(
                      entry: e,
                      now: now,
                      wide: wide,
                      onOpen: widget.onOpen,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CountdownPageCard extends StatelessWidget {
  const _CountdownPageCard({
    required this.entry,
    required this.now,
    required this.wide,
    required this.onOpen,
  });

  final CalendarEntry entry;
  final DateTime now;
  final bool wide;
  final void Function(CalendarEntry entry, BuildContext rowCtx) onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final live = liveCountdown(entry, now);
    if (live == null) return const SizedBox.shrink();
    final accent = calendarColor(entry.color, entry.role, colors);
    final stripeColor = live.isPast ? colors.text3 : accent;

    final meta = <String>[
      _targetCaption(entry, live),
      calendarRoleLabel(entry.role),
      if (live.age != null) ageLabel(live.age!),
    ].join(' · ');

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.title.style.copyWith(color: colors.text),
              ),
            ),
            if (entry.pinned) ...[
              const SizedBox(width: 6),
              Icon(AppIcons.pin, size: 14, color: colors.text3),
            ],
          ],
        ),
        const SizedBox(height: 3),
        Text(
          meta,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppText.caption.style.copyWith(color: colors.text2),
        ),
      ],
    );

    final unitTiles = live.isReached
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs + 2),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: colors.isDark ? 0.18 : 0.12),
              borderRadius: BorderRadius.circular(Radii.small),
            ),
            child: Text(
              live.statusLabel,
              style: AppText.bodyStrong.style.copyWith(color: accent),
            ),
          )
        : Wrap(
            spacing: Space.xs + 2,
            runSpacing: Space.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Text(
                  live.statusLabel,
                  style: AppText.caption.style.copyWith(
                    color: live.isPast ? colors.text3 : colors.text2,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              for (final u in live.units)
                Container(
                  constraints: const BoxConstraints(minWidth: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.fill,
                    borderRadius: BorderRadius.circular(Radii.small),
                    border: Border.all(color: colors.separator),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        u.formatted,
                        maxLines: 1,
                        style: AppText.title.style.copyWith(
                          fontSize: 17,
                          height: 1.1,
                          color: live.isPast ? colors.text2 : colors.text,
                          fontFeatures: _tabularFigures,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        u.label,
                        maxLines: 1,
                        style: AppText.caption.style.copyWith(
                          fontSize: 10.5,
                          height: 1.1,
                          color: colors.text3,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );

    return Builder(
      builder: (rowCtx) => SurfaceCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          key: Key('countdownCard-${entry.id}'),
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: () => onOpen(entry, rowCtx),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m + 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 4,
                  height: wide ? 44 : 56,
                  decoration: BoxDecoration(
                    color: stripeColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: Space.m),
                Expanded(
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(child: titleBlock),
                            const SizedBox(width: Space.l),
                            unitTiles,
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            titleBlock,
                            const SizedBox(height: Space.s + 2),
                            unitTiles,
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
