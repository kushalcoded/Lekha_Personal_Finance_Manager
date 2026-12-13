import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:personal_expanse_tracker/models/expense/expense_model.dart';
import 'package:personal_expanse_tracker/services/export/export_service.dart';

void main() {
  // The fonts built into PDF have no ₹: every amount came out as a box, with
  // nothing but a line in the debug log to say so.
  testWidgets('a PDF can write the amounts in it', (tester) async {
    final complaints = <String>[];
    final file = await tester.runAsync(
      () => _printing(complaints, () {
        return const ExportService().generatePdf(
          dataset: ExportDataset(
            expenses: [
              Expense(
                id: '1',
                userId: 'u',
                amount: 1234.5,
                category: 'Food',
                description: 'Dinner · Split ₹2,469',
                date: DateTime(2026, 12, 1),
                createdAt: DateTime(2026, 12, 1),
              ),
            ],
            receivables: const [],
            payables: const [],
            recurringTemplates: const [],
            budget: const ExportBudgetSnapshot(budget: 15000, spent: 1234.5),
          ),
          includeAnalyticsSummary: true,
          darkTheme: false,
          title: 'Lekha',
          fileNameBase: 'lekha',
        );
      }),
    );
    expect(file!.bytes.length, greaterThan(1000));
    expect(complaints, isEmpty);
    // PDF_OUT=<file> keeps a copy to look at.
    if (Platform.environment['PDF_OUT'] case final path?) {
      File(path).writeAsBytesSync(file.bytes);
    }
  });
}

/// Runs [work], collecting what it prints: the PDF library only reports a
/// missing character that way.
Future<T> _printing<T>(List<String> into, Future<T> Function() work) =>
    runZoned(
      work,
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => into.add(line),
      ),
    );
