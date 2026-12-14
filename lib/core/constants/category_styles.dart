import 'package:flutter/material.dart';

import '../../models/category/expense_category.dart';
import 'app_icons.dart';

class CategoryStyle {
  final IconData icon;
  final Color color;

  const CategoryStyle({required this.icon, required this.color});

  Color get tint => color.withValues(alpha: 0.12);
  Color get chipTint => color.withValues(alpha: 0.18);
}

class CategoryStyles {
  /// Curated Material icon allowlist. Custom categories (and Gemini's icon
  /// suggestions) may only reference these keys, which keeps every icon
  /// statically referenced and therefore tree-shake safe (no APK bloat).
  static const Map<String, IconData> iconOptions = {
    'restaurant': AppIcons.utensils,
    'fastfood': AppIcons.sandwich,
    'local_pizza': AppIcons.pizza,
    'local_cafe': AppIcons.coffee,
    'local_bar': AppIcons.martini,
    'local_grocery_store': AppIcons.shoppingBasket,
    'local_gas_station': AppIcons.fuel,
    'shopping_bag': AppIcons.shoppingBag,
    'shopping_cart': AppIcons.shoppingCart,
    'checkroom': AppIcons.shirt,
    'people': AppIcons.users,
    'diamond': AppIcons.gem,
    'home': AppIcons.house,
    'receipt_long': AppIcons.receiptText,
    'subscriptions': AppIcons.tv,
    'flight': AppIcons.plane,
    'hotel': AppIcons.bedDouble,
    'beach_access': AppIcons.umbrella,
    'local_hospital': AppIcons.heartPulse,
    'medical_services': AppIcons.briefcaseMedical,
    'local_pharmacy': AppIcons.pill,
    'favorite': AppIcons.heart,
    'fitness_center': AppIcons.dumbbell,
    'spa': AppIcons.flower2,
    'card_giftcard': AppIcons.gift,
    'celebration': AppIcons.partyPopper,
    'cake': AppIcons.cake,
    'movie': AppIcons.clapperboard,
    'music_note': AppIcons.music,
    'sports_esports': AppIcons.gamepad2,
    'trending_up': AppIcons.trendingUp,
    'savings': AppIcons.piggyBank,
    'account_balance': AppIcons.landmark,
    'credit_card': AppIcons.creditCard,
    'directions_car': AppIcons.car,
    'directions_bus': AppIcons.bus,
    'train': AppIcons.trainFront,
    'two_wheeler': AppIcons.bike,
    'local_taxi': AppIcons.carTaxiFront,
    'lightbulb': AppIcons.lightbulb,
    'bolt': AppIcons.zap,
    'water_drop': AppIcons.droplet,
    'wifi': AppIcons.wifi,
    'phone_android': AppIcons.smartphone,
    'school': AppIcons.graduationCap,
    'book': AppIcons.bookOpen,
    'pets': AppIcons.pawPrint,
    'child_care': AppIcons.baby,
    'build': AppIcons.wrench,
    'cleaning_services': AppIcons.brushCleaning,
    'park': AppIcons.trees,
    'category': AppIcons.shapes,
  };

  /// Midnight Terminal category tint family (mockup: amber/teal/sky/tan/
  /// purple…) — consistent saturation and lightness so every hue sits calmly
  /// on the dark ground. Used for the color picker and deterministic
  /// fallbacks. Violet is deliberately absent: violet means tappable.
  static const List<String> paletteHex = [
    '#F0A13B', // amber
    '#E8906A', // coral
    '#D8A878', // sand
    '#C7B08A', // tan
    '#A3BF7B', // sage
    '#7BC98F', // green
    '#5AB5A5', // teal
    '#6BC0CE', // cyan
    '#64B5E8', // sky
    '#8FA3BF', // slate blue
    '#8F9FE0', // periwinkle
    '#C08AD8', // purple
    '#CE93C4', // orchid
    '#D98BB0', // pink
    '#E8879C', // rose
    '#9AA1AD', // neutral slate
  ];

  /// Old muted palette → its Midnight Terminal replacement. Custom
  /// categories saved before the redesign carry these hexes in Hive; the
  /// remap converts them at render time without rewriting storage.
  static const Map<String, String> _legacyHex = {
    '#6E8FA5': '#64B5E8',
    '#7C6FAF': '#8F9FE0',
    '#6EA39B': '#5AB5A5',
    '#8A9B6E': '#7BC98F',
    '#9B7C7C': '#E8879C',
    '#6E7F9C': '#8FA3BF',
    '#9C7E6E': '#E8906A',
    '#7E9C85': '#A3BF7B',
    '#7A9C8B': '#6BC0CE',
    '#8E8A6D': '#A3BF7B',
    '#B18AA8': '#CE93C4',
    '#7FA8A8': '#5AB5A5',
    '#8A7C9A': '#C08AD8',
    '#6D8AAE': '#64B5E8',
    '#B07A7A': '#D98BB0',
    '#9A8C6E': '#C7B08A',
    '#8A8A8A': '#9AA1AD',
  };

  /// Built-in styles, on the Midnight Terminal tint family (Food amber,
  /// Shopping teal, Transport sky, Utilities tan — straight from the mockup).
  static const Map<String, CategoryStyle> _styles = {
    'Food': CategoryStyle(icon: AppIcons.utensils, color: Color(0xFFF0A13B)),
    'Fuel': CategoryStyle(icon: AppIcons.fuel, color: Color(0xFFE8906A)),
    'Shopping': CategoryStyle(
      icon: AppIcons.shoppingBag,
      color: Color(0xFF5AB5A5),
    ),
    'Friends': CategoryStyle(icon: AppIcons.users, color: Color(0xFF7BC98F)),
    'Subscriptions': CategoryStyle(icon: AppIcons.tv, color: Color(0xFF8F9FE0)),
    'Travel': CategoryStyle(icon: AppIcons.plane, color: Color(0xFF6BC0CE)),
    'Health': CategoryStyle(
      icon: AppIcons.heartPulse,
      color: Color(0xFFE8879C),
    ),
    'Bills': CategoryStyle(
      icon: AppIcons.receiptText,
      color: Color(0xFF8FA3BF),
    ),
    'Entertainment': CategoryStyle(
      icon: AppIcons.clapperboard,
      color: Color(0xFFC08AD8),
    ),
    'Investment': CategoryStyle(
      icon: AppIcons.trendingUp,
      color: Color(0xFFA3BF7B),
    ),
    'Luxury': CategoryStyle(icon: AppIcons.gem, color: Color(0xFFCE93C4)),
    'Miscellaneous': CategoryStyle(
      icon: AppIcons.shapes,
      color: Color(0xFF9AA1AD),
    ),
    'Rent': CategoryStyle(icon: AppIcons.house, color: Color(0xFFD8A878)),
    'Gifts': CategoryStyle(icon: AppIcons.gift, color: Color(0xFFD98BB0)),
    'Transport': CategoryStyle(icon: AppIcons.car, color: Color(0xFF64B5E8)),
    'Utilities': CategoryStyle(
      icon: AppIcons.lightbulb,
      color: Color(0xFFC7B08A),
    ),
    'Healthcare': CategoryStyle(icon: AppIcons.heart, color: Color(0xFFE8879C)),
    'Other': CategoryStyle(icon: AppIcons.shapes, color: Color(0xFF9AA1AD)),
  };

  /// Runtime overlay populated from the user's custom categories. Checked
  /// before the built-in map so every render site (dashboard, analytics,
  /// expense list, etc.) reflects edits without any changes to those widgets.
  // ponytail: global static overlay, fine for this single-user app; move to a
  // provider-scoped map if multi-user styling is ever needed.
  static final Map<String, CategoryStyle> _overlay = {};

  /// Rebuild the overlay from the current custom category list.
  static void applyCustom(List<ExpenseCategory> categories) {
    _overlay
      ..clear()
      ..addEntries(
        categories.map(
          (c) => MapEntry(
            c.name,
            CategoryStyle(
              icon: iconForKey(c.iconKey),
              color: parseHex(c.colorHex),
            ),
          ),
        ),
      );
  }

  static IconData iconForKey(String key) {
    return iconOptions[key] ?? AppIcons.shapes;
  }

  static Color parseHex(String hex) {
    final normalized = '#${hex.trim().replaceAll('#', '').toUpperCase()}';
    var value = (_legacyHex[normalized] ?? normalized).replaceAll('#', '');
    if (value.length == 6) value = 'FF$value';
    final parsed = int.tryParse(value, radix: 16);
    return parsed == null ? const Color(0xFF9AA1AD) : Color(parsed);
  }

  /// Stable palette color for a name when no explicit style exists.
  static String fallbackHexFor(String name) {
    if (name.isEmpty) return '#9AA1AD';
    return paletteHex[name.hashCode.abs() % paletteHex.length];
  }

  static CategoryStyle of(String category) {
    final overlay = _overlay[category];
    if (overlay != null) return overlay;
    final builtin = _styles[category];
    if (builtin != null) return builtin;
    return CategoryStyle(
      icon: AppIcons.shapes,
      color: parseHex(fallbackHexFor(category)),
    );
  }
}
