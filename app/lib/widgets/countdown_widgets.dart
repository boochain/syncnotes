import 'dart:async';

import 'package:flutter/material.dart';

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

class _LiveCountdownTickerState extends State<LiveCountdownTicker>
    with WidgetsBindingObserver {
  Timer? _timer;
  DateTime _now = DateTime.now();
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final next = state == AppLifecycleState.resumed;
    if (next == _foreground) return;
    _foreground = next;
    if (next && mounted) {
      setState(() => _now = DateTime.now());
    }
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
    if (!widget.active || !_foreground) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

/// Inline live preview displayed inside [CalendarEditor] once the countdown
/// toggle is turned on (flat tonal strip with zero nested card border).
class CountdownEditorPreview extends StatelessWidget {
  const CountdownEditorPreview({super.key, required this.entry});

  final CalendarEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return LiveCountdownTicker(
      builder: (context, now) {
        final live = liveCountdown(entry, now);
        if (live == null) return const SizedBox.shrink();
        return Padding(
          key: const Key('calendarCountdownPreview'),
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 3,
                height: 32,
                decoration: BoxDecoration(
                  color: live.isPast ? colors.text3 : colors.accent,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      live.compactText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.title.style.copyWith(
                        fontSize: 17,
                        color: live.isPast ? colors.text2 : colors.accent,
                        fontFeatures: _tabularFigures,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _targetCaption(entry, live),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(
                        color: colors.text3,
                        fontFeatures: _tabularFigures,
                      ),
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
    return Builder(
      builder: (rowCtx) => InkWell(
        key: Key('homeCountdown-${entry.id}'),
        borderRadius: BorderRadius.circular(Radii.small),
        onTap: () => onOpen(entry, rowCtx),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.style.copyWith(color: colors.text),
                    ),
                  ),
                  const SizedBox(width: Space.s),
                  Text(
                    formatIsoDate(live.target),
                    style: AppText.caption.style.copyWith(
                      color: colors.text3,
                      fontFeatures: _tabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                live.compactText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.title.style.copyWith(
                  fontSize: 15.5,
                  height: 1.2,
                  color: live.isPast ? colors.text3 : colors.accent,
                  fontWeight: FontWeight.w500,
                  fontFeatures: _tabularFigures,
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

enum _CountdownStatusFilter { all, upcoming, past, pinned }

class _CountdownFullPageState extends State<CountdownFullPage> {
  _CountdownStatusFilter _status = _CountdownStatusFilter.all;
  CalendarRole? _role; // null = all roles
  bool _descending = false;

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

    return LayoutBuilder(
      builder: (context, constraints) {
        final wideCard = constraints.maxWidth >= 620;
        return LiveCountdownTicker(
          builder: (context, now) {
            final upcomingList = <CalendarEntry>[];
            final pastList = <CalendarEntry>[];
            final pinnedList = <CalendarEntry>[];
            final roleCounts = <CalendarRole, int>{};
            for (final e in entries) {
              final live = liveCountdown(e, now);
              if (live?.isPast ?? false) {
                pastList.add(e);
              } else {
                upcomingList.add(e);
              }
              if (e.pinned) pinnedList.add(e);
              roleCounts[e.role] = (roleCounts[e.role] ?? 0) + 1;
            }

            List<CalendarEntry> visible = switch (_status) {
              _CountdownStatusFilter.upcoming => upcomingList,
              _CountdownStatusFilter.past => pastList,
              _CountdownStatusFilter.pinned => pinnedList,
              _CountdownStatusFilter.all => entries,
            };
            if (_role != null) {
              visible = visible.where((e) => e.role == _role).toList();
            } else {
              visible = List.of(visible);
            }
            if (_descending) {
              visible.sort((a, b) {
                final ca = liveCountdown(a, now);
                final cb = liveCountdown(b, now);
                if (ca == null && cb == null) return a.title.compareTo(b.title);
                if (ca == null) return 1;
                if (cb == null) return -1;
                // Keep upcoming entries ahead of elapsed entries even when
                // sorting farthest-first so active targets stay on top.
                if (ca.isPast != cb.isPast) return ca.isPast ? 1 : -1;
                final sa = ca.isPast ? -ca.totalSeconds : ca.totalSeconds;
                final sb = cb.isPast ? -cb.totalSeconds : cb.totalSeconds;
                final cmp = sb.compareTo(sa);
                return cmp != 0 ? cmp : a.title.compareTo(b.title);
              });
            }

            final visibleUpcoming = visible
                .where((e) => !(liveCountdown(e, now)?.isPast ?? false))
                .length;
            final visiblePast = visible.length - visibleUpcoming;

            String statusTitle(_CountdownStatusFilter s) => switch (s) {
              _CountdownStatusFilter.all => tr('全部', 'All'),
              _CountdownStatusFilter.upcoming => tr('进行中', 'Upcoming'),
              _CountdownStatusFilter.past => tr('已过', 'Elapsed'),
              _CountdownStatusFilter.pinned => tr('已置顶', 'Pinned'),
            };

            int statusCount(_CountdownStatusFilter s) => switch (s) {
              _CountdownStatusFilter.all => entries.length,
              _CountdownStatusFilter.upcoming => upcomingList.length,
              _CountdownStatusFilter.past => pastList.length,
              _CountdownStatusFilter.pinned => pinnedList.length,
            };

            final statusSummary = tr(
              '共 ${visible.length} 项 · 进行中 $visibleUpcoming · 已过 $visiblePast',
              '${visible.length} shown · $visibleUpcoming upcoming · $visiblePast elapsed',
            );

            final sortBtn = Tooltip(
              message: _descending ? tr('切换为最近优先', 'Sort nearest first') : tr('切换为最远优先', 'Sort farthest first'),
              child: InkWell(
                key: const Key('countdownSort'),
                borderRadius: BorderRadius.circular(Radii.small),
                onTap: () => setState(() => _descending = !_descending),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(AppIcons.sort, size: 14, color: colors.text2),
                      const SizedBox(width: 4),
                      OpticalText(
                        _descending ? tr('最远优先', 'Farthest') : tr('最近优先', 'Nearest'),
                        style: AppText.caption.buttonStyle.copyWith(color: colors.text2),
                      ),
                    ],
                  ),
                ),
              ),
            );

            final listPane = visible.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.xxl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(AppIcons.inProgress, size: 28, color: colors.text3),
                          const SizedBox(height: Space.s),
                          Text(
                            tr('当前筛选下没有倒计时', 'No countdowns match this filter'),
                            style: AppText.bodyStrong.style.copyWith(color: colors.text2),
                          ),
                          const SizedBox(height: Space.m),
                          OutlinedButton(
                            onPressed: () => setState(() {
                              _status = _CountdownStatusFilter.all;
                              _role = null;
                            }),
                            child: Text(tr('查看全部', 'Show all')),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.only(bottom: Space.xxl),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.m),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                statusSummary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.style.copyWith(color: colors.text3, fontFeatures: _tabularFigures),
                              ),
                            ),
                            sortBtn,
                          ],
                        ),
                      ),
                      for (var i = 0; i < visible.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: Space.m),
                          child: _CountdownPageCard(
                            entry: visible[i],
                            now: now,
                            wide: wideCard,
                            featured: i == 0 && !(liveCountdown(visible[i], now)?.isPast ?? false),
                            onOpen: widget.onOpen,
                          ),
                        ),
                    ],
                  );

            // Unified single-column calm filter bar (eliminates double-sidebar
            // crowding on desktop while keeping all filter keys reachable).
            return Align(
              key: const Key('calendarCountdowns'),
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.m),
                      child: Wrap(
                        spacing: Space.m,
                        runSpacing: Space.s,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          PillSegmented<_CountdownStatusFilter>(
                            dense: true,
                            selected: _status,
                            onChanged: (v) => setState(() => _status = v),
                            segments: [
                              for (final s in _CountdownStatusFilter.values)
                                Segment(
                                  key: Key('countdownFilter-${s.name}'),
                                  value: s,
                                  label: statusTitle(s),
                                  count: statusCount(s),
                                ),
                            ],
                          ),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _CountdownCompactRoleChip(
                                  key: const Key('countdownRole-all'),
                                  label: tr('全部类型', 'All types'),
                                  selected: _role == null,
                                  onTap: () => setState(() => _role = null),
                                ),
                                for (final r in CalendarRole.values) ...[
                                  const SizedBox(width: Space.xs),
                                  _CountdownCompactRoleChip(
                                    key: Key('countdownRole-${calendarRoleWire(r)}'),
                                    label: '${calendarRoleLabel(r)}${(roleCounts[r] ?? 0) > 0 ? ' · ${roleCounts[r]}' : ''}',
                                    selected: _role == r,
                                    onTap: () => setState(() => _role = _role == r ? null : r),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: listPane),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _CountdownCompactRoleChip extends StatelessWidget {
  const _CountdownCompactRoleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final br = BorderRadius.circular(Radii.small);
    return Material(
      color: selected ? colors.accentContainer : Colors.transparent,
      borderRadius: br,
      child: InkWell(
        onTap: onTap,
        borderRadius: br,
        hoverColor: baseWash(colors),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OpticalText(
                label,
                style: (selected ? AppText.bodyStrong : AppText.body).buttonStyle.copyWith(
                  color: selected ? colors.onAccentContainer : colors.text2,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountdownPageCard extends StatelessWidget {
  const _CountdownPageCard({
    required this.entry,
    required this.now,
    required this.wide,
    required this.featured,
    required this.onOpen,
  });

  final CalendarEntry entry;
  final DateTime now;
  final bool wide;
  final bool featured;
  final void Function(CalendarEntry entry, BuildContext rowCtx) onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final live = liveCountdown(entry, now);
    if (live == null) return const SizedBox.shrink();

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
          style: AppText.caption.style.copyWith(
            color: colors.text3,
            fontFeatures: _tabularFigures,
          ),
        ),
      ],
    );

    // Calm Stitch tabular readout directly on card surface (no colored pill
    // boxes, no heavy bordered sub-tiles, single blue accent for active/today).
    final readout = Column(
      crossAxisAlignment: wide ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          live.compactText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppText.headline.style.copyWith(
            fontSize: featured ? 22 : 19,
            height: 1.2,
            fontWeight: FontWeight.w500,
            color: live.isPast
                ? colors.text3
                : (featured || live.isReached ? colors.accent : colors.text),
            fontFeatures: _tabularFigures,
          ),
        ),
      ],
    );

    return Builder(
      builder: (rowCtx) => SurfaceCard(
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.card),
          child: InkWell(
            key: Key('countdownCard-${entry.id}'),
            borderRadius: BorderRadius.circular(Radii.card),
            onTap: () => onOpen(entry, rowCtx),
            child: Stack(
              children: [
                if (featured || live.isReached)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 3,
                    child: ColoredBox(color: colors.accentFill),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.l),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(child: titleBlock),
                            const SizedBox(width: Space.xl),
                            readout,
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            titleBlock,
                            const SizedBox(height: Space.s + 2),
                            readout,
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
