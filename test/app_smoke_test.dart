import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pettyfloat/data/cash_store.dart';
import 'package:pettyfloat/domain/day.dart';
import 'package:pettyfloat/domain/entry.dart';
import 'package:pettyfloat/main.dart';

import 'support/memory_cash_file.dart';

const Day _today = Day(2026, 3, 10);

/// A store with one site, a INR 10,000 float and some spend, two lines of it
/// unvouched.
Future<CashStore> _seeded({MemoryCashFile? file}) async {
  final store = CashStore(file ?? MemoryCashFile());
  final site = await store.addSite('Tower B', custodian: 'Ramesh');
  await store.setFloat(siteId: site!.id, amountMinor: 1000000, onDate: _today);
  await store.addExpense(
    siteId: site.id,
    amountMinor: 25000,
    onDate: _today,
    category: ExpenseCategory.transport,
    payee: 'Auto to gate 2',
  );
  await store.addExpense(
    siteId: site.id,
    amountMinor: 8000,
    onDate: _today,
    category: ExpenseCategory.tea,
  );
  return store;
}

Future<void> _pump(WidgetTester tester, CashStore store) async {
  // A tall surface so the whole scrolling screen is built: these tests are
  // about what the screens say, not about where it lands on a phone.
  tester.view.physicalSize = const Size(1000, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(PettyFloatApp(store: store));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty book says it is empty, not that all is well', (
    tester,
  ) async {
    final store = CashStore(MemoryCashFile());
    await _pump(tester, store);
    expect(find.text('No sites in this book yet'), findsOneWidget);
    expect(find.textContaining('not a clean bill of health'), findsOneWidget);
  });

  testWidgets('the dashboard shows the derived cash and the unvouched figure', (
    tester,
  ) async {
    final store = await _seeded();
    await _pump(tester, store);

    // 10,000 less 250 less 80.
    expect(find.text('INR 9,670.00'), findsWidgets);
    // Both expenses are unvouched here, so that is the whole 330.
    expect(find.text('INR 330.00'), findsWidgets);
    expect(find.textContaining('has no voucher. Chase the paper.'), findsOne);
    expect(
      find.textContaining('Why unvouched spend has its own line'),
      findsOne,
    );
    expect(find.text('Tower B'), findsOneWidget);
    expect(find.textContaining('Custodian: Ramesh'), findsOneWidget);
  });

  testWidgets('a site screen replays the box and names the next top-up', (
    tester,
  ) async {
    final store = await _seeded();
    await _pump(tester, store);
    await tester.tap(find.text('Tower B'));
    await tester.pumpAndSettle();

    expect(find.text('Where the box stands'), findsOneWidget);
    expect(find.text('Cash in hand'), findsOneWidget);
    expect(
      find.textContaining('pay exactly this and the box is back at the float'),
      findsOneWidget,
    );
    expect(find.text('3 entries, newest first'), findsOneWidget);
    expect(find.text('NO VOUCHER'), findsNWidgets(2));
    expect(
      find.textContaining('It is not a count of anything creditable'),
      findsOneWidget,
    );
  });

  testWidgets('the replenishment slip asks for the spend outstanding', (
    tester,
  ) async {
    final store = await _seeded();
    await _pump(tester, store);
    await tester.tap(find.text('Tower B'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Replenishment slip'));
    await tester.pumpAndSettle();

    expect(find.text('Replenishment slip'), findsOneWidget);
    expect(
      find.textContaining('AMOUNT REQUESTED:  INR 330.00'),
      findsOneWidget,
    );
    expect(find.textContaining('nothing is sent by this app'), findsOneWidget);
  });

  testWidgets('recording an expense past the cash in hand is refused loudly', (
    tester,
  ) async {
    final file = MemoryCashFile();
    final store = CashStore(file);
    final site = await store.addSite('Tower B');
    await store.setFloat(siteId: site!.id, amountMinor: 50000, onDate: _today);
    await _pump(tester, store);
    await tester.tap(find.text('Tower B'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Record an expense'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '800');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<ExpenseCategory>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tools and consumables').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Save without a voucher photo'));
    await tester.pumpAndSettle();

    expect(find.text('Not recorded - the cash is not there'), findsOneWidget);
    expect(find.textContaining('short by INR 300.00'), findsOneWidget);
    // Nothing went in, so nothing can look saved.
    expect(store.book.entries.length, 1);
  });

  testWidgets('an expense with no photo saves and is counted as unvouched', (
    tester,
  ) async {
    final store = CashStore(MemoryCashFile());
    final site = await store.addSite('Tower B');
    await store.setFloat(siteId: site!.id, amountMinor: 100000, onDate: _today);
    await _pump(tester, store);
    await tester.tap(find.text('Tower B'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Record an expense'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '45.50');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<ExpenseCategory>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tea and refreshments').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Save without a voucher photo'));
    await tester.pumpAndSettle();

    expect(find.text('Expense recorded.'), findsOneWidget);
    final position = store.book.positionFor(site.id);
    expect(position.unreimbursedSpendMinor, 4550);
    expect(position.unreimbursedUnvouchedMinor, 4550);
    expect(position.unvouchedCount, 1);
  });

  testWidgets('the settings screen verifies the chain and says what it means', (
    tester,
  ) async {
    final store = await _seeded();
    await _pump(tester, store);
    await tester.tap(find.byTooltip('Settings, verify and export'));
    await tester.pumpAndSettle();

    expect(find.text('Hash chain'), findsOneWidget);
    expect(
      find.textContaining('All 3 entries chain correctly'),
      findsOneWidget,
    );
    expect(
      find.textContaining('What the chain does and does not show'),
      findsOneWidget,
    );
    expect(
      find.textContaining('What is stored, and who can read it'),
      findsOneWidget,
    );
    expect(find.textContaining('/memory/pettyfloat-book.json'), findsOneWidget);
  });

  testWidgets('a device that cannot store anything says so on the dashboard', (
    tester,
  ) async {
    final store = CashStore(MemoryCashFile(writable: false));
    await _pump(tester, store);
    expect(find.textContaining('nothing can be kept'), findsWidgets);
  });

  testWidgets('a broken chain is shown as broken, naming the entry', (
    tester,
  ) async {
    final file = MemoryCashFile();
    await _seeded(file: file);
    // Tamper with the stored file the way somebody with the device would.
    file.book = file.book!.replaceFirst(
      '"amountMinor":25000',
      '"amountMinor":1',
    );
    final reopened = CashStore(file);
    await reopened.load();
    await _pump(tester, reopened);

    expect(find.textContaining('The hash chain breaks at entry'), findsWidgets);
    expect(find.textContaining('This book does not add up'), findsWidgets);
  });
}
