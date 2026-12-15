import 'dart:io' show File;

import 'package:flutter/material.dart';

import '../data/cash_store.dart';
import '../data/voucher_camera.dart';
import '../domain/day.dart';
import '../domain/disclosures.dart';
import '../domain/entry.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// Records money paid out of the box, or corrects an expense already in it.
Future<void> showExpenseSheet(
  BuildContext context, {
  required String siteId,
  PettyEntry? correcting,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ExpenseSheet(siteId: siteId, correcting: correcting),
);

/// Records money the office put back into the box.
Future<void> showReplenishSheet(
  BuildContext context, {
  required String siteId,
  PettyEntry? correcting,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ReplenishSheet(siteId: siteId, correcting: correcting),
);

/// Records the float the office has sanctioned, or changes it.
Future<void> showFloatSheet(
  BuildContext context, {
  required String siteId,
  PettyEntry? correcting,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _FloatSheet(siteId: siteId, correcting: correcting),
);

/// Offers the two ways to fix an entry, both of which append rather than edit.
Future<void> showCorrectionSheet(
  BuildContext context, {
  required PettyEntry entry,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _CorrectionChoices(entry: entry),
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'replace':
      switch (entry.kind) {
        case EntryKind.expense:
          await showExpenseSheet(
            context,
            siteId: entry.siteId,
            correcting: entry,
          );
        case EntryKind.replenishment:
          await showReplenishSheet(
            context,
            siteId: entry.siteId,
            correcting: entry,
          );
        case EntryKind.floatSet:
          await showFloatSheet(
            context,
            siteId: entry.siteId,
            correcting: entry,
          );
        case EntryKind.reversal:
          break;
      }
    case 'cancel':
      await _cancelEntry(context, entry);
  }
}

Future<void> _cancelEntry(BuildContext context, PettyEntry entry) async {
  final reason = await showDialog<String>(
    context: context,
    builder: (context) => const _ReasonDialog(
      title: 'Cancel this entry',
      hint: 'Why - for example, this was recorded twice',
    ),
  );
  if (reason == null || !context.mounted) return;
  final store = CashScope.read(context);
  final result = await store.reverseEntry(
    entryId: entry.id,
    reason: reason,
    onDate: Day.of(DateTime.now()),
  );
  if (!context.mounted) return;
  if (result is Refused) {
    await showRefusal(context, 'Not recorded', result.reason);
  } else {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Cancelled by a new entry. The original line stays in the book, '
          'struck through.',
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- expense

class _ExpenseSheet extends StatefulWidget {
  const _ExpenseSheet({required this.siteId, this.correcting});

  final String siteId;
  final PettyEntry? correcting;

  @override
  State<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends State<_ExpenseSheet> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.correcting == null
        ? ''
        : minorToDecimalString(widget.correcting!.amountMinor),
  );
  late final TextEditingController _payee = TextEditingController(
    text: widget.correcting?.payee ?? '',
  );
  late final TextEditingController _note = TextEditingController(
    text: widget.correcting?.note ?? '',
  );
  late final TextEditingController _invoice = TextEditingController(
    text: widget.correcting?.invoiceNo ?? '',
  );
  late final TextEditingController _gstin = TextEditingController(
    text: widget.correcting?.supplierGstin ?? '',
  );
  late final TextEditingController _reason = TextEditingController();

  late ExpenseCategory? _category = widget.correcting?.category;
  late Day _onDate = widget.correcting?.onDate ?? Day.of(DateTime.now());
  late VoucherRef? _voucher = widget.correcting?.voucher;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _payee.dispose();
    _note.dispose();
    _invoice.dispose();
    _gstin.dispose();
    _reason.dispose();
    super.dispose();
  }

  bool get _isCorrection => widget.correcting != null;

  @override
  Widget build(BuildContext context) {
    final store = CashScope.of(context);
    final book = store.book;
    final position = book.positionFor(widget.siteId);
    final gstinText = _gstin.text.trim();

    return _SheetFrame(
      title: _isCorrection ? 'Replace this expense' : 'Record an expense',
      children: <Widget>[
        MoneyRow(
          label: 'Cash in the box now',
          minor: position.cashInHandMinor,
          currency: book.currency,
          strong: true,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Amount paid out (${book.currency.code})',
            helperText:
                'Whole or with two decimals. More than two decimal places is '
                'rejected, never rounded.',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<ExpenseCategory>(
          initialValue: _category,
          decoration: const InputDecoration(labelText: 'What it was for'),
          // Every item carries an explicit value and there is no placeholder
          // item: an unselected dropdown stays null and the save button is
          // disabled, rather than a label becoming the stored value.
          items: <DropdownMenuItem<ExpenseCategory>>[
            for (final c in ExpenseCategory.values)
              DropdownMenuItem<ExpenseCategory>(value: c, child: Text(c.label)),
          ],
          onChanged: (value) => setState(() => _category = value),
        ),
        const SizedBox(height: 12),
        _DateField(
          label: 'Date the money was spent (as you state it)',
          day: _onDate,
          onPicked: (d) => setState(() => _onDate = d),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _payee,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Paid to (optional)'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Note (optional)',
            helperText: 'Which block, whose top-up, which machine',
          ),
        ),
        const SizedBox(height: 16),
        _VoucherPicker(
          voucher: _voucher,
          path: store.voucherPath(_voucher),
          busy: _busy,
          onCapture: _capture,
          onClear: () => setState(() => _voucher = null),
        ),
        const SizedBox(height: 16),
        Text(
          'Supplier paperwork',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _invoice,
          decoration: const InputDecoration(
            labelText: 'Invoice or bill number (optional)',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _gstin,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: 'Supplier GSTIN (optional)',
            helperText: gstinText.isEmpty
                ? 'Shape is checked only. Nothing is looked up.'
                : looksLikeGstin(gstinText)
                ? 'In GSTIN shape. Not verified with any registry.'
                : 'Not in GSTIN shape (15 characters). Saved as typed.',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const DisclosureNote(kTaxCaptureDisclosure),
        if (_isCorrection) ...<Widget>[
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(
              labelText: 'Why this replaces the earlier line',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const DisclosureNote(kAppendOnlyDisclosure),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _canSave ? _save : null,
          child: Text(
            _voucher == null
                ? 'Save without a voucher photo'
                : 'Save with the voucher photo',
          ),
        ),
        if (_voucher == null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Saving with no photo is allowed and the expense is counted in '
              'full. It is shown separately as unvouched so somebody chases '
              'the paper. An expense you leave out of the book is worse than '
              'one with no photo.',
            ),
          ),
        const DisclosureNote(kVoucherEvidence),
      ],
    );
  }

  bool get _canSave =>
      !_busy &&
      _category != null &&
      parseMoney(_amount.text) != null &&
      (!_isCorrection || _reason.text.trim().isNotEmpty);

  Future<void> _capture(VoucherSource source) async {
    setState(() => _busy = true);
    final ref = await CashScope.read(context).captureVoucher(source);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ref != null) _voucher = ref;
    });
  }

  Future<void> _save() async {
    final amount = parseMoney(_amount.text);
    final category = _category;
    if (amount == null || category == null) return;
    setState(() => _busy = true);
    final store = CashScope.read(context);
    final result = await store.addExpense(
      siteId: widget.siteId,
      amountMinor: amount,
      onDate: _onDate,
      category: category,
      payee: _payee.text,
      note: _note.text,
      voucher: _voucher,
      invoiceNo: _invoice.text,
      supplierGstin: _gstin.text,
      supersedesId: widget.correcting?.id ?? '',
      correctionReason: _reason.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    await _finish(context, result, 'Expense recorded.');
  }
}

// ----------------------------------------------------------- replenishment

class _ReplenishSheet extends StatefulWidget {
  const _ReplenishSheet({required this.siteId, this.correcting});

  final String siteId;
  final PettyEntry? correcting;

  @override
  State<_ReplenishSheet> createState() => _ReplenishSheetState();
}

class _ReplenishSheetState extends State<_ReplenishSheet> {
  final TextEditingController _amount = TextEditingController();
  late final TextEditingController _payee = TextEditingController(
    text: widget.correcting?.payee ?? '',
  );
  late final TextEditingController _note = TextEditingController(
    text: widget.correcting?.note ?? '',
  );
  final TextEditingController _reason = TextEditingController();
  late Day _onDate = widget.correcting?.onDate ?? Day.of(DateTime.now());
  bool _busy = false;
  bool _prefilled = false;

  @override
  void dispose() {
    _amount.dispose();
    _payee.dispose();
    _note.dispose();
    _reason.dispose();
    super.dispose();
  }

  bool get _isCorrection => widget.correcting != null;

  @override
  Widget build(BuildContext context) {
    final store = CashScope.of(context);
    final book = store.book;
    final position = book.positionFor(widget.siteId);
    final expected = position.unreimbursedSpendMinor;

    // Prefilled with the figure that restores the float, because that is what
    // an imprest replenishment is. The user can change it; if they do, the
    // difference is flagged for ever rather than absorbed.
    if (!_prefilled) {
      _prefilled = true;
      _amount.text = minorToDecimalString(
        _isCorrection ? widget.correcting!.amountMinor : expected,
      );
    }

    final typed = parseMoney(_amount.text);
    final difference = typed == null ? 0 : typed - expected;

    return _SheetFrame(
      title: _isCorrection
          ? 'Replace this replenishment'
          : 'Record a replenishment',
      children: <Widget>[
        MoneyRow(
          label: 'Sanctioned float',
          minor: position.sanctionedFloatMinor,
          currency: book.currency,
        ),
        MoneyRow(
          label: 'Cash in the box now',
          minor: position.cashInHandMinor,
          currency: book.currency,
        ),
        MoneyRow(
          label: 'Spend outstanding',
          minor: expected,
          currency: book.currency,
          strong: true,
          note: 'paying exactly this restores the float',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Amount received (${book.currency.code})',
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (typed != null && difference != 0)
          FlagChip(
            text:
                'That is ${formatMoneyAbs(difference, book.currency)} '
                '${difference > 0 ? 'more' : 'less'} than the spend '
                'outstanding, so the box will NOT be back at its float. It '
                'will be recorded as it happened and flagged.',
            ink: AppTheme.warnInk,
          ),
        const SizedBox(height: 12),
        _DateField(
          label: 'Date the money came in (as you state it)',
          day: _onDate,
          onPicked: (d) => setState(() => _onDate = d),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _payee,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Received from (optional)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Note (optional)'),
        ),
        if (_isCorrection) ...<Widget>[
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(
              labelText: 'Why this replaces the earlier line',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        const DisclosureNote(kReplenishmentDisclosure),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _canSave ? _save : null,
          child: const Text('Save'),
        ),
      ],
    );
  }

  bool get _canSave =>
      !_busy &&
      (parseMoney(_amount.text) ?? 0) > 0 &&
      (!_isCorrection || _reason.text.trim().isNotEmpty);

  Future<void> _save() async {
    final amount = parseMoney(_amount.text);
    if (amount == null) return;
    setState(() => _busy = true);
    final store = CashScope.read(context);
    final result = await store.addReplenishment(
      siteId: widget.siteId,
      amountMinor: amount,
      onDate: _onDate,
      payee: _payee.text,
      note: _note.text,
      supersedesId: widget.correcting?.id ?? '',
      correctionReason: _reason.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    await _finish(context, result, 'Replenishment recorded.');
  }
}

// ------------------------------------------------------------------ float

class _FloatSheet extends StatefulWidget {
  const _FloatSheet({required this.siteId, this.correcting});

  final String siteId;
  final PettyEntry? correcting;

  @override
  State<_FloatSheet> createState() => _FloatSheetState();
}

class _FloatSheetState extends State<_FloatSheet> {
  final TextEditingController _amount = TextEditingController();
  late final TextEditingController _note = TextEditingController(
    text: widget.correcting?.note ?? '',
  );
  final TextEditingController _reason = TextEditingController();
  late Day _onDate = widget.correcting?.onDate ?? Day.of(DateTime.now());
  bool _busy = false;
  bool _prefilled = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _reason.dispose();
    super.dispose();
  }

  bool get _isCorrection => widget.correcting != null;

  @override
  Widget build(BuildContext context) {
    final store = CashScope.of(context);
    final book = store.book;
    final position = book.positionFor(widget.siteId);

    if (!_prefilled) {
      _prefilled = true;
      _amount.text = minorToDecimalString(
        _isCorrection
            ? widget.correcting!.amountMinor
            : position.sanctionedFloatMinor,
      );
    }

    final typed = parseMoney(_amount.text);
    final delta = typed == null ? 0 : typed - position.sanctionedFloatMinor;

    return _SheetFrame(
      title: position.floatOpened
          ? 'Change the sanctioned float'
          : 'Record the sanctioned float',
      children: <Widget>[
        if (position.floatOpened)
          MoneyRow(
            label: 'Float now',
            minor: position.sanctionedFloatMinor,
            currency: book.currency,
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Sanctioned float (${book.currency.code})',
            helperText:
                'The fixed amount of cash the office keeps this box topped up '
                'to. Not the amount being handed over today.',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (typed != null && delta != 0)
          FlagChip(
            text: delta > 0
                ? 'The office hands over '
                      '${formatMoneyAbs(delta, book.currency)} more cash, and '
                      'the box goes up by the same.'
                : 'The custodian hands '
                      '${formatMoneyAbs(delta, book.currency)} back to the '
                      'office, and the box goes down by the same.',
            ink: delta > 0 ? AppTheme.inInk : AppTheme.warnInk,
          ),
        const SizedBox(height: 12),
        _DateField(
          label: 'Date it takes effect (as you state it)',
          day: _onDate,
          onPicked: (d) => setState(() => _onDate = d),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          decoration: const InputDecoration(
            labelText: 'Note (optional)',
            helperText: 'Who sanctioned it, against what',
          ),
        ),
        if (_isCorrection) ...<Widget>[
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(
              labelText: 'Why this replaces the earlier line',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _canSave ? _save : null,
          child: const Text('Save'),
        ),
      ],
    );
  }

  bool get _canSave =>
      !_busy &&
      parseMoney(_amount.text) != null &&
      (!_isCorrection || _reason.text.trim().isNotEmpty);

  Future<void> _save() async {
    final amount = parseMoney(_amount.text);
    if (amount == null) return;
    setState(() => _busy = true);
    final store = CashScope.read(context);
    final result = await store.setFloat(
      siteId: widget.siteId,
      amountMinor: amount,
      onDate: _onDate,
      note: _note.text,
      supersedesId: widget.correcting?.id ?? '',
      correctionReason: _reason.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    await _finish(context, result, 'Float recorded.');
  }
}

// ------------------------------------------------------------- shared bits

/// Closes the sheet on success, or shows the refusal and stays put.
///
/// A refusal never closes the sheet, so nobody walks away thinking an entry
/// went in when it did not.
Future<void> _finish(
  BuildContext context,
  AppendResult result,
  String okMessage,
) async {
  switch (result) {
    case Refused(:final reason, :final shortfallMinor):
      await showRefusal(
        context,
        shortfallMinor > 0
            ? 'Not recorded - the cash is not there'
            : 'Not recorded',
        reason,
      );
    case Appended():
      if (!context.mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(okMessage)));
  }
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: 16,
      right: 16,
      top: 16,
      bottom: MediaQuery.of(context).viewInsets.bottom + 24,
    ),
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.day,
    required this.onPicked,
  });

  final String label;
  final Day day;
  final ValueChanged<Day> onPicked;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: DateTime(day.year, day.month, day.dayOfMonth),
          firstDate: DateTime(now.year - 3),
          lastDate: now,
          helpText: 'Date you state the money moved',
        );
        if (picked != null) onPicked(Day.of(picked));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          helperText:
              'This is what you assert. The book also stamps the moment the '
              'entry was written, from this device clock, and that one cannot '
              'be typed.',
          helperMaxLines: 4,
        ),
        child: Text(day.display),
      ),
    );
  }
}

class _VoucherPicker extends StatelessWidget {
  const _VoucherPicker({
    required this.voucher,
    required this.path,
    required this.busy,
    required this.onCapture,
    required this.onClear,
  });

  final VoucherRef? voucher;
  final String? path;
  final bool busy;
  final ValueChanged<VoucherSource> onCapture;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('Voucher photo', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        if (path != null)
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(10)),
            child: Image.file(
              File(path!),
              height: 140,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  const Text('That photo could not be read back.'),
            ),
          ),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy ? null : () => onCapture(VoucherSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Camera'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy ? null : () => onCapture(VoucherSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Gallery'),
              ),
            ),
          ],
        ),
        if (voucher != null)
          TextButton(
            onPressed: busy ? null : onClear,
            child: const Text('Remove the photo from this draft'),
          ),
      ],
    );
  }
}

class _CorrectionChoices extends StatelessWidget {
  const _CorrectionChoices({required this.entry});

  final PettyEntry entry;

  @override
  Widget build(BuildContext context) => _SheetFrame(
    title: 'Correct ${entry.kind.label.toLowerCase()} ${entry.id}',
    children: <Widget>[
      const DisclosureNote(kAppendOnlyDisclosure),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => Navigator.of(context).pop('replace'),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Replace it with corrected details'),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).pop('cancel'),
        icon: const Icon(Icons.block_outlined),
        label: const Text('Cancel it - this never happened'),
      ),
    ],
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _text,
      autofocus: true,
      maxLines: 2,
      decoration: InputDecoration(labelText: widget.hint),
      onChanged: (_) => setState(() {}),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Keep it'),
      ),
      FilledButton(
        onPressed: _text.text.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop(_text.text.trim()),
        child: const Text('Cancel the entry'),
      ),
    ],
  );
}
