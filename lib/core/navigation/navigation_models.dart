import 'package:flutter/material.dart';

import '../constants/app_icons.dart';

/// Navigation item model
class NavigationItem {
  final String id;
  final String label;
  final IconData icon;

  const NavigationItem({
    required this.id,
    required this.label,
    required this.icon,
  });
}

/// Bottom navigation tabs. Receivables + Payables live under Debts; History
/// folds into Insights; Settings is reached from the dashboard header.
enum NavigationTab { dashboard, expenses, insights, debts }

/// Extension to get navigation item details
extension NavigationTabExtension on NavigationTab {
  String get label {
    switch (this) {
      case NavigationTab.dashboard:
        return 'Home';
      case NavigationTab.expenses:
        return 'Expenses';
      case NavigationTab.insights:
        return 'Insights';
      case NavigationTab.debts:
        return 'Debts';
    }
  }

  IconData get icon {
    switch (this) {
      case NavigationTab.dashboard:
        return AppIcons.house;
      case NavigationTab.expenses:
        return AppIcons.receiptText;
      case NavigationTab.insights:
        return AppIcons.chartPie;
      case NavigationTab.debts:
        return AppIcons.handCoins;
    }
  }

  String get id => name;

  NavigationItem toItem() => NavigationItem(id: id, label: label, icon: icon);

  static NavigationTab fromId(String id) {
    return NavigationTab.values.firstWhere(
      (tab) => tab.name == id,
      orElse: () => NavigationTab.dashboard,
    );
  }
}

/// List of all navigation items
final List<NavigationItem> navigationItems = [
  NavigationTab.dashboard,
  NavigationTab.expenses,
  NavigationTab.insights,
  NavigationTab.debts,
].map((tab) => tab.toItem()).toList();
