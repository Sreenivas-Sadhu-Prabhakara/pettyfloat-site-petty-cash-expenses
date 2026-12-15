# PettyFloat — site petty cash and the imprest float

Offline Flutter app for the petty-cash box on a construction site. A **fixed
imprest float** per site, every payment drawn against it with a category and a
photo voucher, a replenishment that pays back **exactly what was spent** so the
box goes back to the float, and an owner dashboard across sites that shows
unvouched spend as its own figure.

Part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/) —
open-source software for micro and small businesses in India and the
Philippines. Explainer:
<https://sreenivas-sadhu-prabhakara.github.io/pettyfloat-site-petty-cash-expenses/>

## What it does

Site advances and petty cash leak because the cash goes out all day and the
paper arrives weeks later, if at all. This app is the cash box modelled on the
accounting system a petty-cash book is supposed to use.

The office sanctions a float — say INR 10,000 — and hands that cash to the
custodian. Expenses are drawn against it. When the custodian asks for money, the
amount is not a round number and not the float: it is exactly what has been spent
since the last top-up, which is the figure that restores the box to the float.

So the whole app rests on one identity:

```
cash in hand = sanctioned float - spend not yet reimbursed
```

**Cash in hand is not stored anywhere.** It is derived by replaying every entry
from the first one, each time a screen draws it. There is no running total to
nudge and no balance field to edit, and replaying the same book twice gives the
same answer twice — asserted in `test/cashbook_test.dart`, including after a
round trip through storage.

Three behaviours matter more than the happy path:

- **Physical cash cannot go below zero.** An expense bigger than the cash in
  hand is not a negative balance; it means a replenishment was never recorded,
  or an expense is in twice, or it belongs to another site. The app **refuses
  the entry** and names the shortfall. Nothing is clamped to zero and no
  negative box is ever written. If a book already on the device replays below
  zero, the site screen leads with a reconciliation error naming the amount,
  instead of showing the figure as a balance.
- **A wrong replenishment is flagged, not absorbed.** A top-up that is not the
  amount outstanding is recorded as it actually arrived; the difference stays
  outstanding and carries a flag naming it for as long as the book exists. The
  sanctioned float is never adjusted to make the two agree.
- **Unvouched is its own number.** An expense with no photo is still an expense:
  recorded in full, counted in full, and shown separately on the expense line,
  on the site, in the owner totals and in the replenishment slip. It is
  deliberately not folded into a spend total, because the total is what an owner
  glances at and the unvouched part is what they need.

The register is **append-only**: no edit path, no delete path, no back-dating of
the record. A correction is a new entry naming the one it replaces; the wrong
line stays visible for ever, struck through, and out of every total. A reversal
cancels an entry that should never have existed, with a stated reason.

Each entry carries two separate, labelled dates: the moment it was written, from
the device clock and not typeable, and the date the custodian **asserts** the
money moved.

### Tamper-evidence, stated exactly

Each entry hashes the previous entry's hash together with its own contents
(`package:crypto`, sha256), so changing a figure, deleting a line, reordering
the book or swapping a voucher photo breaks the chain, and the check in Settings
names the entry where it breaks. The canonical form carries a **version tag**
(`pettyfloat-entry-v1`) and each entry stores the tag it was written under, so
adding a field in a later release does not make chains already on site phones
verify as broken.

What it shows: this file has not been altered since it was written on this
device. What it does **not** show: that an entry was true when it was written.
It cannot stop a false voucher being photographed. There is no signature and no
second party.

## Who it's for

Site supervisors and small contractors in India and the Philippines who hold
cash for a site, and the owner paying for several sites who currently cannot see
what each one spent. Built for one hand, a cheap phone, bright light and no
time.

## The named rules it implements

**None.** That is the honest table, and it is deliberate.

| Rule | What this tool does |
|---|---|
| Petty cash as a statutory register | There is **no prescribed petty-cash book** in either country that this tool reproduces. Petty cash is an accounting control. Every column order and every line of the replenishment slip is **this tool's own working layout**, kept in exactly one file (`lib/domain/export.dart`), stated in the UI, in the exported file's own first lines, and here. Check it against what your auditor, your contract or your tax adviser requires before you rely on it. |
| Input tax credit (India) — Central Goods and Services Tax Act, 2017 and its rules | **Not implemented.** The app records only what you captured: whether an invoice or bill number was typed, and whether a supplier GSTIN was typed. It never says an expense is creditable or eligible. Most petty-cash spending either does not qualify for credit at all or needs a proper tax invoice rather than a hand-written slip, and the conditions change — ask your tax adviser and **check current rules**. |
| Supplier GSTIN | **Shape checked only**: 15 characters in the usual pattern. The check character is not recomputed and no registry is contacted, because the app makes no network calls. A pass means "this looks like it was copied off an invoice", never "this supplier is registered" and never anything about credit. |
| Expense substantiation (Philippines) — National Internal Revenue Code of 1997, as amended, and BIR regulations made under it | **Not implemented.** Named here so you know which regime the paperwork sits under, not because this tool does anything about it. |

The app ships **no tax rate, no threshold, no slab, no deadline and no
eligibility rule**, so there is nothing in it to go stale. The one number it
does ship is the low-float warning threshold (default 25 per cent of the float),
which is this tool's own working default, is user-editable in Settings, is
labelled as the tool's own, and changes nothing in the book or in any total — it
only decides when a prompt appears.

## Install and run

Flutter 3.44 or newer (Dart 3.12).

```sh
git clone https://github.com/sreenivas-sadhu-prabhakara/pettyfloat-site-petty-cash-expenses.git
cd pettyfloat-site-petty-cash-expenses

flutter pub get
flutter run                 # on a connected phone or emulator

flutter test                # 130 tests: the imprest arithmetic, the chain, the layouts
flutter analyze
dart format --output=none --set-exit-if-changed .

flutter build apk --release # Android
flutter build ios --release # iOS, on a Mac with Xcode
```

Three dependencies, each doing something the app cannot do itself: `crypto`
(sha256 for the chain and the voucher names), `path_provider` (the app's own
private folder), `image_picker` (the camera). No state-management package — the
app has one piece of shared state and uses an `InheritedNotifier`. No share
package — an export is shown as text and copied with the clipboard Flutter
already has.

### Fonts, and why there is no web build in this repo

The app bundles **Roboto** from the Flutter SDK (`fonts/`, Apache 2.0, licence
at `fonts/LICENSE-Roboto.txt`) and asks for it by family in the theme, so no
glyph is ever fetched from a font server.

Bundling is not enough on its own. Flutter web asks Google's font server for a
Noto fallback **per character** for things like an em dash, a middle dot or a
curly apostrophe, even when the bundled family declares them — one stray
typographic character in one label is one outbound request from an app that
promises none. So every character in `lib/` is **plain ASCII**, enforced by
`test/ascii_strings_test.dart` against an allow-list that is deliberately empty.
Amounts are shown with the ISO currency code (`INR 1,200.00`) rather than a
currency sign for the same reason.

**This repo ships no web build, and no `web/` folder.** The targets are Android
and iOS. GitHub Pages serves the hand-written explainer in `docs/`, which is
plain HTML and CSS with a self-only CSP.

That decision was measured, not assumed. Before release the app was built for
web into an uncommitted folder, served locally and driven in a real browser
(headless Chromium, Playwright). It rendered and worked, with no page errors —
and it made **three requests to Google's CDNs**, all of them from the Flutter
web engine rather than from this app's code:

- `www.gstatic.com/flutter-canvaskit/.../canvaskit.js` and `canvaskit.wasm` —
  **even with** `--dart-define=FLUTTER_WEB_CANVASKIT_URL=/canvaskit/` and a
  complete `canvaskit/` folder sitting in the build output. The define did not
  reach the generated bootstrap loader; pinning it needs a hand-edited
  `web/index.html` that calls the loader with an explicit `canvasKitBaseUrl`.
- `fonts.gstatic.com/s/roboto/...woff2` — the engine's own default Roboto,
  fetched despite this app bundling Roboto itself and asking for it by family.

Two Google requests from an app that promises none is not a thing to ship and
quietly footnote, so there is no web build here. On Android and iOS none of this
applies: the font is in the bundle, and the **release Android manifest declares
no `INTERNET` permission at all** (only the debug and profile manifests do, for
Flutter's own hot reload). `/web/` and `/build/` are gitignored.

What *is* shipped was checked the same way: the `docs/` page was driven in the
same browser and made **zero requests to any external origin** — five requests
in total, all to its own origin — with zero console errors, in both light and
dark theme.

## Scope and accuracy — what it does NOT do

- **No cloud sync and no backend.** The book lives on one phone. It cannot be
  opened on a second phone, a supervisor and the office cannot hold it at once,
  and there is **no automatic backup** — if the phone is lost, wiped or reset,
  the book goes with it. The manual CSV and owner summary are the only backup
  and you have to remember to take them.
- **No official form, return or statutory register.** See the rules table.
- **No input tax credit decision.** See the rules table.
- **A voucher photo is not proof.** It is a photograph of paper taken at a
  stated time, which cannot be swapped later without breaking the chain. It does
  not show that the money was spent, that the price was right, or that the work
  was done. And a missing photo is not a missing expense.
- **The chain shows the file is unaltered, not that the entries are true.**
- **It is the cash box and nothing else.** No wages, no attendance, no measured
  work, no sub-contractor accounts. A labour top-up paid out of the box is petty
  cash here and a wage line elsewhere, and this tool does not reconcile the two.
  For the same site: labour attendance and wages are
  [`mustersite-labour-attendance-wages`](https://sreenivas-sadhu-prabhakara.github.io/mustersite-labour-attendance-wages/),
  and sub-contractor work orders and running balances are
  [`subledger-sub-contractor-work-order`](https://sreenivas-sadhu-prabhakara.github.io/subledger-sub-contractor-work-order/).
- **It is not an accounting package** and it calculates no interest, no
  depreciation and no tax.
- **Nothing is sent by this app.** A replenishment slip is text put on your
  clipboard for you to paste and send yourself. The app has no messaging
  permission, no network permission it uses, and makes no network calls.

### Money

Every amount is a whole number of **minor units** — paise for INR, centavos for
PHP — held in an `int`, with the unit named in the data model and the currency
code shown in the UI and the exports. Never a binary float.

Amounts are only ever added and subtracted, so nothing rounds. An amount typed
with a third decimal place is **rejected**, not rounded into a figure the
custodian did not type. The one division in the app is the low-float threshold,
which rounds **half away from zero** to the nearest minor unit —
`percentOfMinor` in `lib/domain/money.dart`, tested at the boundary in
`test/money_test.dart`.

### Your data, and who can read it

Everything stays on the device: the book in the app's own private folder
(`pettyfloat-book.json`), the voucher photos in a `vouchers/` folder beside it.
No account, no server, no sync, no analytics, no network calls.

Voucher photos are pictures of paper and often carry a name, a vehicle number, a
phone number or a signature. Every photo file is **named by the sha256 of its own
contents** — no payee, no site and no amount ever appears in a file name, export
file names carry no identifier either, and nothing is written to a log
(`test/domain_purity_test.dart` fails the build on a `print`).

**Who can read the local data:** anyone holding this unlocked phone; anyone who
can read the app's private folder, which on a rooted or jailbroken device means
any app on it; anyone with physical access to an unlocked device; and anyone you
hand an export file or a copied slip to. There is no password on the book
itself and nothing in it is encrypted at rest beyond whatever the device's own
full-disk encryption provides.

## Layout

```
lib/domain/     pure Dart, no Flutter: money, dates, entries, the replay, the chain,
                the one layout file, the sentences this tool must not soften
lib/data/       storage (one JSON file + a vouchers folder), the store, the camera
lib/ui/         the screens
test/           130 tests; the imprest arithmetic is the bulk of them
docs/           the GitHub Pages explainer
fonts/          bundled Roboto + its licence
```

MIT licensed.
