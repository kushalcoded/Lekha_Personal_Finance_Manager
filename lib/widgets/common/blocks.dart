import 'package:flutter/material.dart';

import '../../core/constants/app_icons.dart';
import '../../core/constants/category_styles.dart';
import '../../theme/app_theme.dart';

/// The one loud block on a screen, holding its main number.
///
/// At most one per screen: a second one is just two things shouting.
class HeroBlock extends StatelessWidget {
  final String label;
  final String value;
  final String? caption;

  /// Anything under the caption, such as a progress bar.
  final Widget? child;

  /// Marks the number as bad news (over budget, you owe).
  final bool alert;
  final VoidCallback? onTap;

  const HeroBlock({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.child,
    this.alert = false,
    this.onTap,
  });

  /// Dark enough to read on the off-white block.
  static const alertColor = Color(0xFFB3261E);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: AppTheme.block,
      borderRadius: BorderRadius.circular(AppTheme.blockRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: AppTheme.blockPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                label,
                style: text.titleSmall?.copyWith(color: AppTheme.onBlockMuted),
              ),
              // A crore with paise still has to fit a 320dp phone.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: text.displayMedium?.copyWith(
                    color: alert ? alertColor : AppTheme.onBlock,
                    height: 1.15,
                  ),
                ),
              ),
              if (caption != null)
                Text(
                  caption!,
                  style: text.bodyMedium?.copyWith(
                    color: AppTheme.onBlockMuted,
                  ),
                ),
              if (child != null) ...[const SizedBox(height: 14), child!],
            ],
          ),
        ),
      ),
    );
  }
}

/// The heading over a group of things, with an optional way to all of them.
class SectionTitle extends StatelessWidget {
  final String text;

  /// Quiet text at the end, such as a day's total.
  final String? trailing;
  final String? action;
  final VoidCallback? onAction;

  const SectionTitle(
    this.text, {
    super.key,
    this.trailing,
    this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge?.copyWith(fontSize: 19),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.only(left: 12),
              ),
              child: Text(action!),
            ),
        ],
      ),
    );
  }
}

/// A round icon in the category's colour.
class CategoryBadge extends StatelessWidget {
  final String category;
  final double size;

  const CategoryBadge(this.category, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final style = CategoryStyles.of(category);
    return RoundBadge(icon: style.icon, color: style.color, size: size);
  }
}

/// A person, by the first letter of their name.
class InitialBadge extends StatelessWidget {
  final String name;
  final double size;

  const InitialBadge(this.name, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: AppTheme.surface2,
      ),
      child: ExcludeSemantics(
        child: Text(
          // By character, not code unit: half an emoji is a crash.
          trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.w700,
            color: AppTheme.text,
          ),
        ),
      ),
    );
  }
}

class RoundBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const RoundBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color.withValues(alpha: 0.18),
    ),
    child: Icon(icon, size: size * 0.48, color: color),
  );
}

/// A row's highlight reaches a little past the row itself, so what is in the
/// row can stay lined up with the headings above it.
class RowHighlight extends StatelessWidget {
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  const RowHighlight({
    super.key,
    this.selected = false,
    this.onTap,
    required this.child,
  });

  static const double _reach = 8;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        left: -_reach,
        right: -_reach,
        top: 0,
        bottom: 0,
        child: Material(
          color: selected ? AppTheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap),
        ),
      ),
      child,
    ],
  );
}

/// A block that opens something: icon, two lines, and where it leads.
class LinkBlock extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const LinkBlock({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.blockRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTheme.iconInset,
            vertical: 12,
          ),
          child: Row(
            children: [
              RoundBadge(icon: icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              Icon(AppIcons.chevronRight, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// लेखा, the app's name. Read out as "Lekha".
class LekhaTitle extends StatelessWidget {
  final double size;
  final Color color;

  const LekhaTitle({super.key, this.size = 36, this.color = AppTheme.text});

  @override
  Widget build(BuildContext context) => Text(
    'लेखा',
    semanticsLabel: 'Lekha',
    textScaler: TextScaler.noScaling,
    style: TextStyle(
      fontFamily: AppTheme.titleFont,
      fontSize: size,
      height: 1.2,
      color: color,
    ),
  );
}
