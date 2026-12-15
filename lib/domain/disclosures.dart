/// The sentences this tool must not soften, kept in one place so the screens,
/// the exports, the README and the Pages explainer all say the same thing.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// Shown wherever an export or a slip appears.
///
/// Every column order and file layout this tool produces lives in exactly one
/// file, `lib/domain/export.dart`. None of it is a prescribed form.
const String kLayoutDisclosure =
    'This layout is this tool\'s own working layout. It is not a prescribed '
    'form, not a statutory register and not any published cash-book format. '
    'Check it against whatever your auditor, your contract or your tax adviser '
    'actually requires before you file it or rely on it.';

/// Shown next to every voucher photo and on the expense screen.
///
/// Both halves matter. A photo does not make an expense true, and a missing
/// photo does not make an expense untrue.
const String kVoucherEvidence =
    'A photo of a voucher is not a verified expense. It is a picture of a '
    'piece of paper, taken at a stated time, that cannot be swapped later '
    'without breaking the chain. It does not show that the money was spent, '
    'that the price was right, or that the work was done. Equally, an expense '
    'with no photo is still an expense: it is recorded, it is counted, and it '
    'is shown separately as unvouched so somebody chases the paper.';

/// Shown on the dashboard beside the unvouched figure.
const String kUnvouchedMeaning =
    'Unvouched spend is money that left the cash box with no photographed '
    'voucher behind it. It is not hidden inside the spend total on purpose: '
    'it is the one number worth looking at every week, and a tool that buries '
    'it in a single figure is no use to the person paying for the site.';

/// Shown anywhere the tax-capture fields appear. The hard line, trap 3 and 10.
const String kTaxCaptureDisclosure =
    'This tool does not decide input tax credit and does not say an expense is '
    'creditable. It records only what you captured: whether you typed an '
    'invoice number and whether you typed a supplier GSTIN. Most petty-cash '
    'spending either does not qualify for credit at all or needs a proper tax '
    'invoice rather than a hand-written slip, and the conditions change. Ask '
    'your tax adviser and check current rules. The GSTIN field is checked for '
    'its shape only - 15 characters in the usual pattern. The check character '
    'is not recomputed and no registry is contacted, because this app makes no '
    'network calls at all.';

/// Shown on the verify screen and anywhere the chain is mentioned.
const String kChainDisclosure =
    'The hash chain shows that this book has not been altered since it was '
    'written on this device. Each entry hashes the entry before it, so '
    'changing a figure, deleting a line or reordering the book breaks the '
    'chain and the check names the entry where it breaks. It does not show '
    'that an entry was true when it was written, and it does not stop whoever '
    'holds the phone from writing a false voucher. There is no signature and '
    'no second party.';

/// Shown on the correction sheet.
const String kAppendOnlyDisclosure =
    'This book is append-only. Nothing here can be edited and nothing can be '
    'deleted. A mistake is fixed by appending a correction that names the '
    'entry it replaces; the wrong line stays in the book for ever, struck '
    'through, with a pointer to what replaced it. Cash in hand is worked out '
    'by replaying the entries every time it is shown, so there is no running '
    'total anyone can nudge.';

/// Shown wherever cash in hand has gone below zero.
const String kNegativeCashDisclosure =
    'Physical cash cannot go below zero. If the entries say the box paid out '
    'more than it held, the entries are wrong, not the box: a replenishment '
    'was never recorded, or an expense was recorded twice, or an expense '
    'belongs to a different site. The amount short is named above. Find it '
    'before you reconcile anything.';

/// Shown on the replenishment sheet.
const String kReplenishmentDisclosure =
    'In an imprest system the office pays back exactly what was spent, which '
    'puts the box back at the sanctioned float. If the figure that arrives is '
    'different, this book records what actually arrived and leaves the '
    'difference outstanding and flagged. It never quietly adjusts the float to '
    'make the two agree.';

/// Shown on the export screen and anywhere a slip is produced.
const String kNoSyncDisclosure =
    'This tool has no server and does not sync. There is no account, no cloud '
    'copy and no automatic backup. A replenishment slip is text handed to you '
    'to copy and send yourself; nothing is sent by this app. An export is a '
    'file handed to you; until you have moved it off this device, the book '
    'exists only here, on this phone.';

/// Where the data lives and who can read it. Trap 9.
const String kPrivacyDisclosure =
    'Everything stays on this device: the book in the app\'s own private '
    'folder, the voucher photos in a folder beside it. Voucher photos are '
    'pictures of paper and often carry a name, a vehicle number, a phone '
    'number or a signature, so the photo files are named by the hash of their '
    'own contents - no payee, no site and no amount ever appears in a file '
    'name, and nothing is written to a log. Who can read it: anyone holding '
    'this unlocked phone, anyone who can read the app\'s private folder - '
    'which on a rooted or jailbroken device means any app on it - and anyone '
    'you hand an export file to. There is no password on the book itself. If '
    'the phone is lost or wiped, the book goes with it.';

/// The statutory frame, named without inventing anything inside it.
const String kStatutoryNote =
    'Petty cash is an accounting control, not a statutory register: there is '
    'no prescribed petty-cash book in either country that this tool '
    'reproduces. Expense substantiation and input tax credit in India sit '
    'under the Central Goods and Services Tax Act, 2017 and its rules, and in '
    'the Philippines under the National Internal Revenue Code of 1997, as '
    'amended, and the Bureau of Internal Revenue regulations made under it. '
    'This tool implements no part of either. It ships no tax rate, no '
    'threshold, no deadline and no eligibility rule, and it does not make '
    'anyone compliant with anything.';
