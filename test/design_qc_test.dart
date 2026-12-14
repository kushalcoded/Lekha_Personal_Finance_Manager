@Tags(['design'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// Transitive via supabase_flutter; Supabase.initialize needs its store mocked.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';

import 'package:personal_expanse_tracker/models/ai/dashboard_insight.dart';
import 'package:personal_expanse_tracker/models/expense/expense_model.dart';
import 'package:personal_expanse_tracker/navigation/app_shell.dart';
import 'package:personal_expanse_tracker/models/pending/pending_transaction.dart';
import 'package:personal_expanse_tracker/models/receivable/receivable_model.dart';
import 'package:personal_expanse_tracker/models/payable/payable_model.dart';
import 'package:personal_expanse_tracker/providers/ai_providers.dart';
import 'package:personal_expanse_tracker/providers/auth/auth_provider.dart';
import 'package:personal_expanse_tracker/providers/email/email_providers.dart';
import 'package:personal_expanse_tracker/providers/sms/sms_providers.dart';
import 'package:personal_expanse_tracker/providers/storage/storage_providers.dart';
import 'package:personal_expanse_tracker/screens/settings/providers/settings_providers.dart';
import 'package:personal_expanse_tracker/screens/analytics/models/analytics_models.dart';
import 'package:personal_expanse_tracker/screens/analytics/providers/debt_analytics_providers.dart';
import 'package:personal_expanse_tracker/screens/analytics/analytics_screen.dart';
import 'package:personal_expanse_tracker/screens/auth/login_screen.dart';
import 'package:personal_expanse_tracker/screens/dashboard/dashboard_screen.dart';
import 'package:personal_expanse_tracker/screens/dashboard/widgets/setup_checklist_card.dart';
import 'package:personal_expanse_tracker/screens/debts/debts_screen.dart';
import 'package:personal_expanse_tracker/screens/debts/person_ledger_screen.dart';
import 'package:personal_expanse_tracker/screens/expenses/expenses_screen.dart';
import 'package:personal_expanse_tracker/providers/clock_provider.dart';
import 'package:personal_expanse_tracker/screens/expenses/widgets/add_expense_modal.dart';
import 'package:personal_expanse_tracker/screens/review/review_screen.dart';
import 'package:personal_expanse_tracker/screens/settings/settings_screen.dart';
import 'package:personal_expanse_tracker/models/share/shared_entry.dart';
import 'package:personal_expanse_tracker/providers/share/share_providers.dart';
import 'package:personal_expanse_tracker/screens/debts/widgets/add_debt_sheet.dart';
import 'package:personal_expanse_tracker/screens/debts/widgets/shared_entry_card.dart';
import 'package:personal_expanse_tracker/screens/onboarding/first_run_sheet.dart';
import 'package:personal_expanse_tracker/screens/onboarding/restoring_screen.dart';
import 'package:personal_expanse_tracker/screens/settings/widgets/connect_email_screen.dart';
import 'package:personal_expanse_tracker/screens/settings/widgets/manage_category_budgets_screen.dart';
import 'package:personal_expanse_tracker/screens/expenses/recurring_screen.dart';
import 'package:personal_expanse_tracker/screens/history_screen.dart';
import 'package:personal_expanse_tracker/screens/settings/widgets/manage_payment_methods_screen.dart';
import 'package:personal_expanse_tracker/screens/settings/widgets/manage_categories_screen.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:personal_expanse_tracker/services/storage/hive_service.dart';
import 'package:personal_expanse_tracker/services/supabase/supabase_service.dart';
import 'package:personal_expanse_tracker/theme/app_theme.dart';
import 'package:personal_expanse_tracker/widgets/common/ambient_background.dart';

/// Renders every designed surface to PNG so the design can
/// be reviewed as pixels, not just code. Run with:
///
///   flutter test test/design_qc_test.dart --update-goldens
///
/// Tagged `design` and excluded from the default suite (see dart_test.yaml)
/// because goldens are platform/font-sensitive and would be brittle in CI.
const _userId = 'qc-user';

const _phone = Size(390, 844);
const _desktop = Size(1440, 900);

/// Icon font ships with the SDK, not the app — without it every icon paints
/// as a tofu box.
/// Needs FLUTTER_ROOT set to where Flutter is installed.
String? _materialIconsPath() {
  final path =
      '${Platform.environment['FLUTTER_ROOT'] ?? ''}'
      '/bin/cache/artifacts/material_fonts/materialicons-regular.otf';
  return File(path).existsSync() ? path : null;
}

Future<void> _loadFonts() async {
  final icons = _materialIconsPath();
  final fonts = {
    AppTheme.font: [
      for (final weight in [
        'Regular',
        'Medium',
        'SemiBold',
        'Bold',
        'ExtraBold',
      ])
        'assets/fonts/AnekLatin-$weight.ttf',
    ],
    AppTheme.titleFont: ['assets/fonts/RozhaOne-Lekha.ttf'],
    'Lucide': ['assets/fonts/Lucide.ttf'],
    'MaterialIcons': [?icons],
  };
  for (final MapEntry(key: family, value: files) in fonts.entries) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
        File(file).readAsBytes().then((b) => b.buffer.asByteData()),
      );
    }
    await loader.load();
  }
}

/// The one instant the harness pins: only the dashboard's weekday reads it, so
/// nothing here depends on the app agreeing about what day it is. Seeded data
/// stays relative to the real clock — the app's cycle, day headers and charts
/// all compute against `DateTime.now()`, and freezing the data instead of the
/// app just put every expense outside the current cycle.
final _qcNow = DateTime(2026, 1, 15, 10, 30);

Future<void> _seed() async {
  final hive = HiveService();
  final now = DateTime.now();
  DateTime day(int back) => now.subtract(Duration(days: back));
  // Debts print an absolute 'MMM d' and, unlike expenses, are not scoped to
  // the salary cycle — so they can be pinned outright. Seeded relative to the
  // real clock, the ledger golden re-shot itself every single day.
  DateTime debtDay(int back) => _qcNow.subtract(Duration(days: back));

  await hive.setMonthlyBudget(_userId, now, 20000);
  await hive.saveSettings(_userId, {
    'displayName': 'Kushal',
    'currentCycleBudget': 20000.0,
    'currentCycleSalary': 40000.0,
    // A fixed offset, not the 1st of the month: the chip prints the day number,
    // which counted up by one every day and re-shot six goldens with it. The
    // stored key is salaryCycleStartDate — `currentCycleStartDate` is a getter,
    // so seeding that name did nothing at all.
    'salaryCycleStartDate': day(12).toIso8601String(),
    // Fully set up, so the "finish setting up" checklist stays off every other
    // golden — it has one of its own.
    'salaryDay': 7,
    'defaultPaymentMethod': 'GPay',
    // One capped category, so the budget bar and the "no limit" rows both get
    // rendered somewhere.
    'categoryBudgets': {'Food': 1000.0},
  });

  final expenses = [
    ('Swiggy', 'Food', 289.0, 'GPay', 0),
    ('Blinkit', 'Shopping', 412.0, 'GPay', 0),
    ('Metro card', 'Transport', 60.0, 'Card', 1),
    ('Electricity bill', 'Bills', 1240.0, 'Bank Transfer', 1),
    ('Dinner · Split ₹238.80', 'Food', 119.40, 'GPay', 2),
    ('SIP', 'Investment', 4800.0, 'Bank Transfer', 3),
    ('Movie night', 'Entertainment', 640.0, 'Card', 4),
    ('Chai', 'Food', 40.0, 'Cash', 5),
  ];
  for (var i = 0; i < expenses.length; i++) {
    final (desc, cat, amount, method, back) = expenses[i];
    await hive.addExpense(
      Expense(
        id: 'exp_$i',
        userId: _userId,
        amount: amount,
        category: cat,
        description: desc,
        paymentMethod: method,
        date: day(back),
        createdAt: day(back),
        updatedAt: day(back),
      ),
    );
  }

  final receivables = [
    ('Rahul', 300.0, 'Dinner split · Pizza night', 13, false),
    ('Rahul', 150.0, 'Auto fare', 7, false),
    ('Rahul', 500.0, 'Movie tickets', 21, true),
    ('Priya', 800.0, 'Concert ticket', 4, false),
  ];
  for (var i = 0; i < receivables.length; i++) {
    final (person, amount, note, back, paid) = receivables[i];
    await hive.addReceivable(
      Receivable(
        id: 'rec_$i',
        userId: _userId,
        fromPerson: person,
        amount: amount,
        description: note,
        dueDate: debtDay(back - 3),
        isPaid: paid,
        remainingAmount: paid ? 0 : amount,
        createdAt: debtDay(back),
        updatedAt: debtDay(back),
      ),
    );
  }

  await hive.addPayable(
    Payable(
      id: 'pay_0',
      userId: _userId,
      toPerson: 'Aman',
      amount: 300,
      remainingAmount: 300,
      category: 'Friends',
      notes: 'Cab share',
      dueDate: debtDay(2),
      status: PayableStatus.pending,
      settlements: const [],
      createdAt: debtDay(6),
      updatedAt: debtDay(6),
    ),
  );

  // Detected cards print an absolute timestamp, so these two are the one thing
  // seeded at a fixed instant — a relative one re-shot every screen that shows
  // a detection, which is most of them.
  await _setupFlags(true);

  await hive.savePendingTransaction(
    PendingTransaction(
      id: 'pending_0',
      amount: 450,
      dateTime: _qcNow,
      rawBody: 'HDFC Bank: Rs.450 debited via UPI',
      createdAt: _qcNow,
      merchant: 'Blue Tokai Coffee',
    ),
  );
  await hive.savePendingTransaction(
    PendingTransaction(
      id: 'pending_1',
      amount: 2000,
      dateTime: _qcNow.subtract(const Duration(hours: 2)),
      rawBody: 'SBI: Rs.2000 withdrawn at ATM',
      createdAt: _qcNow,
    ),
  );
}

/// The checklist's two discoverability rows are device-local flags, not
/// settings, so the harness sets them the same way the app would.
Future<void> _setupFlags(bool seen) async {
  final box = Hive.box(kLocalPrefsBox);
  if (seen) {
    await box.put('setupSeenCategories', true);
    await box.put('setupSeenPeople', true);
  } else {
    await box.delete('setupSeenCategories');
    await box.delete('setupSeenPeople');
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();

    // Hive stores under a scratch dir: initFlutter() asks path_provider for
    // the documents dir, which has no implementation under flutter_test.
    final dir = await Directory.systemTemp.createTemp('lekha_qc');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(
      fileInput:
          'SUPABASE_URL=http://localhost:54321\n'
          'SUPABASE_ANON_KEY=qc-anon-key\n'
          'EMAIL_SIGN_IN=true',
    );
    await SupabaseService.initialize();
    await HiveService.initialize();
    await _seed();
  });

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget child, {
    Size size = _phone,
    double textScale = 1.0,
    Duration settle = const Duration(milliseconds: 400),
    // Runs against the built screen before the shot — for surfaces that only
    // appear once something is selected.
    Future<void> Function(WidgetTester)? act,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    // Screens read from in-memory stores that main.dart normally fills on
    // launch, so prime them before the first frame.
    final container = ProviderContainer(
      overrides: [
        ...overrides,
        currentUserIdProvider.overrideWithValue(_userId),
        geminiConfiguredProvider.overrideWithValue(false),
        nowProvider.overrideWithValue(() => _qcNow),
        // No session in the harness, so the real provider returns nothing and
        // the card never renders. A fixed summary keeps it in every shot.
        dashboardAiSummaryProvider.overrideWith(
          (ref, userId) async => DashboardSummary(
            generatedAt: DateTime.now(),
            items: const [
              DashboardInsight(
                tone: InsightTone.alert,
                text: '**3** receivables are overdue — follow up',
                target: InsightTarget.debts,
              ),
              DashboardInsight(
                tone: InsightTone.warn,
                text: '**₹12,400** left in budget for 16 days',
                target: InsightTarget.insights,
              ),
              DashboardInsight(
                tone: InsightTone.good,
                text: 'Spending is **8%** below last cycle',
              ),
            ],
          ),
        ),
      ],
    );
    // Disposed at the end of shoot(), not here. addTearDown runs AFTER the
    // framework's "no pending timers" check, so a container still alive at
    // that point keeps every notifier alive with it — including the auth
    // provider's 4s boot-loader fallback, which is what failed the login and
    // settings goldens. The app cancels that timer correctly on dispose; it
    // just never got the chance.
    await container.read(expensesProvider.notifier).fetchExpenses(_userId);
    await container
        .read(receivablesProvider.notifier)
        .fetchReceivables(_userId);
    await container.read(payablesProvider.notifier).fetchPayables(_userId);
    await container.read(settingsProvider.notifier).loadSettings();
    container.read(pendingTransactionsProvider.notifier).refresh();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          builder: (context, child) =>
              AmbientBackground(child: child ?? const SizedBox()),
          home: child,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(settle);
    if (act != null) {
      await act(tester);
      await tester.pump(settle);
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
    // Inside the test body, so every notifier is disposed and every timer
    // cancelled before the framework checks for pending ones.
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  }

  testWidgets('login', (t) => shoot(t, 'mobile_login', const LoginScreen()));
  testWidgets(
    'desktop login',
    (t) => shoot(t, 'desktop_login', const LoginScreen(), size: _desktop),
  );
  testWidgets(
    'front page',
    (t) => shoot(
      t,
      'mobile_front_page',
      const LoginScreen(),
      size: const Size(390, 3560),
    ),
  );
  testWidgets(
    'desktop front page',
    (t) => shoot(
      t,
      'desktop_front_page',
      const LoginScreen(),
      size: const Size(1280, 2020),
    ),
  );
  testWidgets('sign-in code', (t) async {
    final prefs = Hive.box(kLocalPrefsBox);
    await t.runAsync(
      () => prefs.put('signInCode', {
        'email': 'asha@example.com',
        'sentAt': DateTime.now().toIso8601String(),
      }),
    );
    await shoot(
      t,
      'mobile_login_code',
      const LoginScreen(),
      act: (t) => t.enterText(find.byType(TextField), '4831'),
    );
    await t.runAsync(() => prefs.delete('signInCode'));
  });
  testWidgets(
    'bank emails',
    (t) => shoot(
      t,
      'mobile_bank_emails',
      Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Bank emails')),
        body: ConnectEmailView(
          connection: EmailConnection(
            code: 'not-a-real-code',
            lastReceivedAt: DateTime.now().subtract(const Duration(minutes: 5)),
          ),
        ),
      ),
    ),
  );
  testWidgets(
    'dashboard',
    (t) => shoot(t, 'mobile_dashboard', const DashboardScreen()),
  );
  testWidgets(
    'expenses',
    (t) => shoot(t, 'mobile_expenses', const ExpensesScreen()),
  );
  testWidgets(
    'to review',
    (t) => shoot(t, 'mobile_review', const ReviewScreen()),
  );
  testWidgets(
    'to review, choosing',
    (t) => shoot(
      t,
      'mobile_review_choosing',
      const ReviewScreen(),
      act: (t) async {
        await t.tap(find.text('Select'));
        await t.pump();
        await t.tap(find.text('Blue Tokai Coffee'));
      },
    ),
  );
  testWidgets(
    'desktop to review',
    (t) => shoot(t, 'desktop_review', const ReviewScreen(), size: _desktop),
  );
  testWidgets(
    'insights',
    (t) => shoot(t, 'mobile_insights', const AnalyticsScreen()),
  );
  testWidgets('debts', (t) => shoot(t, 'mobile_debts', const DebtsScreen()));
  testWidgets(
    'person ledger',
    (t) => shoot(t, 'mobile_ledger', const PersonLedgerScreen(person: 'Rahul')),
  );
  testWidgets(
    'settings',
    (t) => shoot(t, 'mobile_settings', const SettingsScreen()),
  );
  testWidgets(
    'add expense sheet',
    (t) => shoot(
      t,
      'mobile_add_expense',
      const Scaffold(
        backgroundColor: AppTheme.surface,
        body: SafeArea(child: AddExpenseForm(isDialog: false)),
      ),
    ),
  );
  // Food is capped in the seed, so picking it draws the budget line.
  testWidgets(
    'add expense sheet with a capped category',
    (t) => shoot(
      t,
      'mobile_add_expense_budget',
      const Scaffold(
        backgroundColor: AppTheme.surface,
        body: SafeArea(child: AddExpenseForm(isDialog: false)),
      ),
      act: (t) => t.tap(find.text('Food')),
    ),
  );
  // One sheet for both directions: the old flow made you pick "someone owes
  // me" vs "I owe someone" before it would show you a form at all.
  testWidgets(
    'add debt sheet',
    (t) => shoot(
      t,
      'mobile_add_debt',
      const Scaffold(
        backgroundColor: AppTheme.surface,
        body: SafeArea(child: AddDebtForm()),
      ),
    ),
  );
  // What a guest did, before the owner has decided anything about it.
  testWidgets(
    'shared page cards',
    (t) => shoot(
      t,
      'mobile_shared_entries',
      Scaffold(
        backgroundColor: AppTheme.surface,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                SharedEntryCard(
                  entry: SharedEntry(
                    id: 'e1',
                    spaceId: 's1',
                    personName: 'Rahul',
                    kind: 'expense',
                    total: 1200,
                    payerName: 'Rahul',
                    shares: const {'Rahul': 600, 'Kushal': 600},
                    note: 'Dinner at Toit',
                    occurredOn: _qcNow,
                  ),
                  ownerName: 'Kushal',
                  onAccept: () {},
                  onDismiss: () {},
                ),
                const SizedBox(height: 10),
                PinResetCard(
                  request: PinResetRequest(
                    personId: 'p1',
                    name: 'Rahul',
                    requestedAt: _qcNow,
                  ),
                  onAllow: () {},
                  onDismiss: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  // Only ever on screen mid-sync or after a failure, neither of which a
  // signed-out harness reaches — so it takes plain values.
  testWidgets(
    'sync status line',
    (t) => shoot(
      t,
      'mobile_sync_status',
      Scaffold(
        backgroundColor: AppTheme.ground,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                SyncStatusLine(
                  isSyncing: true,
                  status: 'Restoring…',
                  error: null,
                  onRetry: () {},
                ),
                const SizedBox(height: 12),
                SyncStatusLine(
                  isSyncing: false,
                  status: 'Sync failed',
                  error: 'The server took too long to answer.',
                  onRetry: () {},
                ),
                const SizedBox(height: 12),
                // Idle renders nothing at all.
                SyncStatusLine(
                  isSyncing: false,
                  status: 'Synced',
                  error: null,
                  onRetry: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  // The one blocking screen in the app, and the first thing a reinstall shows.
  testWidgets(
    'restoring',
    (t) => shoot(
      t,
      'mobile_restoring',
      const Scaffold(
        backgroundColor: AppTheme.ground,
        body: Center(child: RestoringDialog()),
      ),
    ),
  );
  testWidgets('first run sheet', (t) async {
    await shoot(
      t,
      'mobile_first_run',
      const Scaffold(
        backgroundColor: AppTheme.surface,
        body: SafeArea(child: FirstRunForm(userId: _userId)),
      ),
    );
  });
  testWidgets('setup checklist', (t) async {
    // Hive writes are real disk I/O and never complete inside testWidgets'
    // fake-async zone — without runAsync the test just hangs.
    await t.runAsync(() => _setupFlags(false));
    await shoot(
      t,
      'mobile_setup_checklist',
      const Scaffold(
        backgroundColor: AppTheme.surface,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: SetupChecklistCard(),
          ),
        ),
      ),
    );
    await t.runAsync(() => _setupFlags(true));
  });
  testWidgets(
    'expense details',
    (t) => shoot(
      t,
      'mobile_expense_details',
      const ExpensesScreen(),
      act: (t) async {
        await t.tap(find.text('Swiggy'));
        await t.pump(const Duration(seconds: 1));
      },
    ),
  );
  testWidgets(
    'recurring',
    (t) => shoot(t, 'mobile_recurring', const RecurringScreen()),
  );
  testWidgets(
    'past cycles',
    (t) => shoot(t, 'mobile_history', const HistoryScreen()),
  );
  testWidgets(
    'payment methods',
    (t) =>
        shoot(t, 'mobile_payment_methods', const ManagePaymentMethodsScreen()),
  );
  testWidgets(
    'categories',
    (t) => shoot(t, 'mobile_categories', const ManageCategoriesScreen()),
  );
  testWidgets(
    'category budgets',
    (t) => shoot(
      t,
      'mobile_category_budgets',
      const ManageCategoryBudgetsScreen(),
    ),
  );

  // The shell carries the labeled sidebar (>=1280) and the icon rail below.
  testWidgets(
    'desktop shell',
    (t) => shoot(t, 'desktop_shell', const AppShell(), size: _desktop),
  );
  testWidgets(
    'tablet shell (icon rail)',
    (t) =>
        shoot(t, 'tablet_shell', const AppShell(), size: const Size(1100, 800)),
  );
  testWidgets(
    'mobile shell (bottom nav)',
    (t) => shoot(t, 'mobile_shell', const AppShell()),
  );
  // The bottom bar has to survive the narrowest phone still shipping, a
  // large phone, and a user running big system fonts — no wrapped labels,
  // no clipping, no collision with the centre button.
  testWidgets(
    'nav on a 320dp phone',
    (t) => shoot(t, 'nav_320', const AppShell(), size: const Size(320, 568)),
  );
  testWidgets(
    'nav on a 430dp phone',
    (t) => shoot(t, 'nav_430', const AppShell(), size: const Size(430, 932)),
  );
  testWidgets(
    'nav at 130% system font',
    (t) => shoot(
      t,
      'nav_large_text',
      const AppShell(),
      size: const Size(360, 800),
      textScale: 1.3,
    ),
  );
  testWidgets(
    'desktop dashboard',
    (t) =>
        shoot(t, 'desktop_dashboard', const DashboardScreen(), size: _desktop),
  );
  testWidgets(
    'desktop expenses',
    (t) => shoot(t, 'desktop_expenses', const ExpensesScreen(), size: _desktop),
  );
  testWidgets(
    'desktop debts',
    (t) => shoot(t, 'desktop_debts', const DebtsScreen(), size: _desktop),
  );
  testWidgets(
    'desktop insights',
    (t) =>
        shoot(t, 'desktop_insights', const AnalyticsScreen(), size: _desktop),
  );
  for (final (name, size) in [
    ('desktop_more_charts', const Size(1440, 1900)),
    ('mobile_more_charts', const Size(390, 2800)),
  ]) {
    testWidgets(
      name,
      (t) => shoot(
        t,
        name,
        const AnalyticsScreen(),
        size: size,
        act: (t) => t.tap(find.text('More charts')),
        // Six months of debts, which the seeded account has no history for.
        overrides: [
          debtTrendProvider.overrideWith(
            (ref, _) => [
              for (final (i, v) in [
                5200,
                3100,
                11200,
                1900,
                1900,
                2000,
              ].indexed)
                TrendPoint(date: DateTime(2026, 7 + i), total: v.toDouble()),
            ],
          ),
          monthlySettlementTotalsProvider.overrideWith(
            (ref, _) => [
              for (final (i, v) in [2400, 4000, 900, 0, 1500, 3100].indexed)
                MonthlyTotal(month: DateTime(2026, 7 + i), total: v.toDouble()),
            ],
          ),
        ],
      ),
    );
  }
}
