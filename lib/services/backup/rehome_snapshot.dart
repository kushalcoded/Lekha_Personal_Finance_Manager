/// Re-address a backup to the account it is being restored into.
///
/// A backup carries the account id it was made under on every record. Restored
/// as it is into a different account, all of it lands under an id nobody is
/// signed in as: present on the device, and invisible. That is every backup
/// made before the app moved to a new backend, where everyone got a new id.
///
/// Pure on purpose: a map in, a new map out. Throws a [FormatException] on
/// anything that is not a Lekha backup, before a single record is touched.
Map<String, dynamic> rehomeSnapshot(
  Map<String, dynamic> snapshot,
  String userId,
) {
  final from = snapshot['userId'];
  if (from is! String || from.isEmpty || snapshot['expenses'] is! List) {
    throw const FormatException('This file is not a Lekha backup.');
  }

  List<Map<String, dynamic>> owned(Object? rows) => [
    if (rows is List)
      for (final row in rows.whereType<Map>())
        Map<String, dynamic>.from(row)..['userId'] = userId,
  ];

  final settings = snapshot['settings'];
  final budgets = snapshot['monthlyBudgets'];
  return {
    ...snapshot,
    'userId': userId,
    for (final key in const [
      'expenses',
      'receivables',
      'payables',
      'recurringTemplates',
    ])
      key: owned(snapshot[key]),
    if (settings is Map)
      'settings': {
        ...Map<String, dynamic>.from(settings),
        if (settings['cycleHistory'] is List)
          'cycleHistory': owned(settings['cycleHistory']),
      },
    // Keyed `<userId>-<year>-<month>`. Anyone else's months stay behind.
    if (budgets is Map)
      'monthlyBudgets': {
        for (final entry in budgets.entries)
          if ('${entry.key}'.startsWith('$from-'))
            '${entry.key}'.replaceFirst('$from-', '$userId-'): entry.value,
      },
  };
}
