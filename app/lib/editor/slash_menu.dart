import 'package:flutter/material.dart';

import '../theme/colors.dart';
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
      color: colors.elevated.withValues(alpha: 0.98),
      elevation: 0,
      borderRadius: BorderRadius.circular(Radii.card),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.card),
          border: Border.all(color: colors.separator),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280, maxWidth: 360),
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: Space.xs),
            shrinkWrap: true,
            itemCount: commands.length,
            itemBuilder: (context, i) {
              final cmd = commands[i];
              final on = i == selected;
              return InkWell(
                key: Key('slashItem-${cmd.type.name}'),
                onTap: () => onSelect(cmd),
                onHover: (h) {
                  if (h) onHover(i);
                },
                child: ColoredBox(
                  color: on ? colors.selected : Colors.transparent,
                  child: SizedBox(
                    height: Sizes.control + 4,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.m),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 36,
                            child: Text(
                              cmd.icon,
                              style: AppText.bodyStrong.style.copyWith(color: colors.text2),
                            ),
                          ),
                          Expanded(
                            child: Text(cmd.label, style: AppText.body.style.copyWith(color: colors.text)),
                          ),
                          Text(cmd.hint, style: AppText.caption.style.copyWith(color: colors.text3)),
                        ],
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
