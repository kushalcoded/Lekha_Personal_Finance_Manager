import 'package:flutter/material.dart';

import '../../../widgets/common/form_bits.dart';

class SaveExpenseButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final bool isEnabled;

  const SaveExpenseButton({
    super.key,
    this.label = 'Save Expense',
    required this.onPressed,
    required this.isEnabled,
  });

  @override
  Widget build(BuildContext context) {
    return GradientButton(
      label: label,
      enabled: isEnabled,
      onPressed: onPressed,
    );
  }
}
