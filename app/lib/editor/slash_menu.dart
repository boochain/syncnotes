import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/ui.dart';
import 'slash.dart';

class SlashMenu extends StatefulWidget {
  const SlashMenu({
    super.key,
    required this.commands,
    required this.selected,
    required this.onSelect,
    required this.onHover,
  });

  final List<SlashCommand> commands;
  final int selected;
  final ValueChanged<SlashCommand> onSelect;
  final ValueChanged<int> onHover;

  @override
  State<SlashMenu> createState() => _SlashMenuState();
}

class _SlashMenuState extends State<SlashMenu> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SlashMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureSelectedVisible());
    }
  }

  void _ensureSelectedVisible() {
    if (!mounted || !_scroll.hasClients || widget.commands.isEmpty) return;
    // Approximate offset accounting for rows (~48px) and group headers (~26px),
    // including the selected item's own group header when it begins a section.
    var top = 6.0;
    final idx = widget.selected.clamp(0, widget.commands.length - 1);
    for (var i = 0; i <= idx; i++) {
      if (i == 0 || widget.commands[i - 1].group != widget.commands[i].group) {
        if (i < idx) {
          top += 26.0;
        }
      }
      if (i < idx) top += 46.0;
    }
    final hasOwnHeader = idx == 0 || widget.commands[idx - 1].group != widget.commands[idx].group;
    final bottom = top + (hasOwnHeader ? 26.0 : 0.0) + 52.0;
    final pos = _scroll.position;
    if (top < pos.pixels) {
      _scroll.jumpTo(top.clamp(0.0, pos.maxScrollExtent));
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      _scroll.jumpTo((bottom - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final commands = widget.commands;
    if (commands.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        child: Text(
          context.t('没有匹配的块类型', 'No matching block types'),
          style: AppText.caption.style.copyWith(color: colors.text3),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        key: const Key('slashMenu'),
        color: colors.elevated,
        elevation: 0,
        borderRadius: BorderRadius.circular(Radii.card),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(color: cardStroke(colors.isDark)),
            boxShadow: floatingShadow(colors.isDark),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 336, maxWidth: 332),
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
              shrinkWrap: true,
              itemCount: commands.length,
              itemBuilder: (context, i) {
                final cmd = commands[i];
                final on = i == widget.selected;
                final showGroup = i == 0 || commands[i - 1].group != cmd.group;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showGroup)
                      Padding(
                        padding: EdgeInsets.fromLTRB(Space.s, i == 0 ? 4 : Space.s + 2, Space.s, 4),
                        child: Text(
                          cmd.group,
                          style: AppText.label.style.copyWith(color: colors.text3, fontSize: 11),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: InkWell(
                        key: Key('slashItem-${cmd.type.name}'),
                        borderRadius: BorderRadius.circular(Radii.small),
                        onTap: () => widget.onSelect(cmd),
                        onHover: (h) {
                          if (h) widget.onHover(i);
                        },
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: on ? colors.selected : Colors.transparent,
                            borderRadius: BorderRadius.circular(Radii.small),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  width: 30,
                                  height: 30,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: on ? colors.accentContainer : colors.fill,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(color: cardStroke(colors.isDark), width: 0.75),
                                  ),
                                  child: Icon(
                                    cmd.glyph,
                                    size: 16,
                                    color: on ? colors.onAccentContainer : colors.text2,
                                  ),
                                ),
                                const SizedBox(width: Space.s + 2),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      OpticalText(
                                        cmd.label,
                                        style: (on ? AppText.bodyStrong : AppText.body).buttonStyle.copyWith(
                                          color: colors.text,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        cmd.hint,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.caption.style.copyWith(
                                          color: colors.text3,
                                          fontSize: 11.5,
                                          height: 1.25,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (cmd.shortcut.isNotEmpty) ...[
                                  const SizedBox(width: Space.s),
                                  OpticalText(
                                    cmd.shortcut,
                                    softWrap: false,
                                    overflow: TextOverflow.visible,
                                    style: AppText.label.buttonStyle.copyWith(
                                      color: colors.text3,
                                      fontFamily: FontTokens.mono,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
