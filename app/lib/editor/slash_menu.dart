import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'slash.dart';

class SlashMenu extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    if (commands.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.xxl, Space.s, Space.m, Space.s),
        child: Text('没有匹配的块类型', style: AppText.caption.style.copyWith(color: colors.text3)),
      );
    }
    return Material(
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
          constraints: const BoxConstraints(maxHeight: 288, maxWidth: 360),
          child: ListView.builder(
            padding: const EdgeInsets.all(Space.xs + 2),
            shrinkWrap: true,
            itemCount: commands.length,
            itemBuilder: (context, i) {
              final cmd = commands[i];
              final on = i == selected;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: InkWell(
                  key: Key('slashItem-${cmd.type.name}'),
                  borderRadius: BorderRadius.circular(Radii.small),
                  onTap: () => onSelect(cmd),
                  onHover: (h) {
                    if (h) onHover(i);
                  },
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: on ? colors.selected : Colors.transparent,
                      borderRadius: BorderRadius.circular(Radii.small),
                    ),
                    child: SizedBox(
                      height: Sizes.control + 4,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Space.s + 2),
                        child: Row(
                          children: [
                            Container(
                              width: 26,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: on ? colors.accentContainer : colors.fill,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                cmd.icon,
                                style: AppText.label.style.copyWith(
                                  color: on ? colors.onAccentContainer : colors.text2,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: Space.s + 2),
                            Expanded(
                              child: Text(
                                cmd.label,
                                style: (on ? AppText.bodyStrong : AppText.body).style.copyWith(color: colors.text),
                              ),
                            ),
                            Text(cmd.hint, style: AppText.caption.style.copyWith(color: colors.text3)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
