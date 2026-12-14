# Group D: Share + Receipts

## 1. Feedback items covered
- Share button/component on everything, especially loans (given/taken) and projects.
- A professional receipt (Easypaisa/JazzCash style) shared as PNG/JPG to WhatsApp etc.
- Use cases: "you owe me X", "I owe you X"; projects: "project 1000, you paid 500 on <date>, 500 remaining".
- Owner unsure whether project instalments exist. Text-only fallback requested.

## 2. Root cause in THIS codebase
- **Instalments exist in both places. Confirmed** (lib/data/database.dart:154 `ProjectPayments`: id, projectId, amountMinor, note, paidAt, createdAt; :177 `LoanPayments`: id, loanId, amountMinor, note, paidAt, createdAt). Streams: `watchProjectPayments` (:1635), `watchLoanPayments` (:676), `repaidTotal` (:753).
- **Data available for a loan receipt. Confirmed:** `Records` loan row (:35-57): type loanGiven/loanTaken, `amountMinor` (principal), `counterparty`, `description`, `occurredAt`, `expectedReturnAt`, `returned`, `returnedAt`. Outstanding = `loanOutstanding(loan, repaid)` (lib/features/money/ui/money_common.dart:23), clamped at 0, 0 if `returned`. Heading wording ("X owes you" / "You owe X") already exists in loan_detail_page.dart.
- **Data for a project receipt. Confirmed:** `Projects` (:132): name, description, `totalAmountMinor`, startDate, endDate, completedAt; payments list; remaining = total - sum(payments). Project detail page already has this arithmetic.
- **Not available: payer/receiver legal name, transaction ID, payment method.** Confirmed: no such columns (schema frozen at v8; settlements and payments store no method). Own name is only `displayNameProvider` (settings_repo.dart:128). Receipt "From/To" must be built from display name + counterparty.
- **No receipt/share-image code exists. Confirmed:** grep finds no `toImage`/`RepaintBoundary` for sharing. `share_plus ^12.0.2` is already a dependency and used as text only: `SharePlus.instance.share(ShareParams(...))` in features/groups/ui/invite_page.dart:199 and group_widgets.dart (`remindPeople`, ~:398). So the text-share plumbing and island "sent" feedback pattern exist and can be copied.
- **Loan/project detail pages have no share action. Confirmed** (loan_detail_page.dart, project_detail_page.dart; no share import).
- **Fonts. Confirmed:** Inter 400/500/600/700 bundled (assets/fonts/inter); Inter has no Arabic/Urdu glyphs. Strong hypothesis: Android falls back to the system Urdu font (Noto Nastaliq/Naskh) automatically in a Flutter `Text`, so Urdu names render but with mismatched metrics.
- **`formatMoney` (lib/core/currency.dart:97). Confirmed:** returns "<symbol> <grouped number>" via NumberFormat with c.locale. It is LTR text. In an RTL paragraph, bidi can reorder the symbol, so wrap amounts in an LTR Directionality (as rolling_money.dart:182 already does). Side note: line 98 has `c.decimals == 0 ? 100 : 100`, a harmless dead branch.
- **Privacy hook. Confirmed:** `balanceHiddenProvider` (settings_repo.dart:141) hides amounts in-app. A receipt sent to someone else is a deliberate disclosure; the existing group "Remind" already follows that rule (balances_tab.dart:351: "A reminder goes to someone else: it carries the real figure").

## 3. How popular apps handled it (sources)
- **Easypaisa/JazzCash.** The post-payment screen shows TID, amount, date, receiver, and users share it as a screenshot (Billqix: https://billqix.com/blog/jazzcash-easypaisa-tid-transaction-id). Merchants say a receipt "without a visible Transaction ID (TID) cannot be verified" (https://faq.z-t.biz/orders-payments-account/how-to-pay-zaintech-technologies-via-pakistani-payment-methods-easypaisa-jazzcash-nayapay-sadapay-raast-1link). **Important:** a "shadow industry of Slip Generator Apps" fakes exactly these receipts (https://tezverify.com/blog/eliminating-fake-payment-screenshot-fraud-pakistan-ecommerce). I found no official guidance from JazzCash/Easypaisa on share-card design, and I did not find SadaPay/NayaPay/Revolut receipt sources in search. Treat their layouts as unverified.
- **Khatabook.** Play listing says merchants send reminder links via SMS/WhatsApp (https://play.google.com/store/apps/details?id=com.vaibhavkalpe.android.khatabook). I found no source on exact wording and **no reports that recipients are annoyed by the reminders**. Reviewer annoyance I found is about promotional calls and loan pitches. General guidance: reminders get ignored when they feel like spam and do not state exact amount and date (https://simplihi.com/blogs/why-your-payment-reminders-on-whatsapp-get-ignored-3145). OkCredit: not researched successfully (guess: same pattern).
- **Splitwise/Venmo.** Searches returned receipt-scanning reviews (https://apps.apple.com/us/app/splitwise/id458023433?see-all=reviews), not share-image complaints. No usable evidence on share-card reactions.
- **WhatsApp compression.** Photos are recompressed (blogs: roughly 1600px standard, up to 4096px HD, always re-encoded); documents are not (https://dev.to/samma1997/whatsapp-image-quality-loss-fix-it-before-sending-2026-223). Marketing blogs, not official docs.
- Gap: evidence for "how recipients react" is thin. Do not claim it.

## 4. Recommended solution
**Shape:** a "Share" action on loan detail and project detail (and each instalment row), opening a FamilyDrawer preview of the receipt with two buttons: **Share image** and **Share text**. Preview-first doubles as the privacy control.

**Packages (versions looked up on pub.dev):**
- `share_plus`: latest 13.3.1 (2026-10-01); project pins ^12.0.2, which is fine. Stay on 12 unless needed; a bump to ^13 is optional and carries Android toolchain risk (12.0.0 and 13.2.0 changelogs touch AGP/Kotlin). API: `SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: 'image/png')], text: ..., subject: ...))`. `XFile` comes from `cross_file` (0.4.0), re-exported by share_plus.
- **No `screenshot` package.** It is 3.0.0 from 2024-05 and only wraps `RepaintBoundary`. Use the built-in: `RenderRepaintBoundary.toImage(pixelRatio: 3)` then `toByteData(format: png)`. Zero new dependencies.
- `path_provider` (already present): write PNG to `getTemporaryDirectory()`, share that path, delete after. Prefer a real file over `XFile.fromData` so the MIME type and filename are explicit ("receipt-<name>-<date>.png").

**Rendering:** put the receipt widget in the preview drawer inside a `RepaintBoundary` with a GlobalKey; capture on tap. Fixed logical width 360 at pixelRatio 3 gives 1080 px wide, about 1080x1500 tall. That is under WhatsApp's HD cap and survives its recompression. PNG with flat colours stays small (~100-250 KB). Offer "Send as file" hint in the text only if quality complaints appear. Off-screen (not-mounted) rendering is more complex (needs OverlayEntry or a separate render tree); preview-first avoids it.

**Theme/design:** the receipt is its own fixed light card regardless of app theme (a shared image should look the same everywhere; dark receipts print and compress badly). Build it from tokens via `AppPalette.of(Brightness.light)`, not raw colours, to pass `design_guard_test`. No gradients, no lime brand outside the mark. Layout: app mark + "Loan receipt" header, big amount (formatMoney), direction line, rows (From, To, Date, Due, Paid so far, Remaining), instalment table (date, amount), footer "Generated by Xpense Tracker", reference id (first 8 of record uuid; it is NOT a bank TID).

**Anti-fraud design (my pushback):** do not mimic Easypaisa/JazzCash branding or layout, and never say "Payment successful". Title it "Statement" / "Acknowledgement of loan" and state "Recorded in Xpense Tracker, not a bank transaction." Otherwise the feature becomes a fake-slip generator in the exact market the sources above describe.

**RTL/Urdu:** per text, detect direction with `intl`'s `Bidi.detectRtlDirectionality` and set `textDirection` and alignment on names/notes; keep amounts and dates in an LTR `Directionality`. Names in Inter fall back to the system Urdu font; verify on a device. Bundling Noto Nastaliq is a size cost (~1MB+) I would not pay until a device test shows ugly output.

**Privacy:** the receipt shows only that loan/project: no balance, no other records, no email. Ignore `balanceHiddenProvider` for the shared receipt (the user chose to send it), but show a one-line preview note, "Shows real amounts". Note text (`description`, instalment `note`) is optional via a toggle, default on for loans, off for notes (they can be private). Do not include group data.

**Text fallback:** pure function `receiptText(...)`, unit-testable, e.g. "Xpense Tracker\nLoan: you owe Ali Rs 1,000. Paid Rs 500 on 12 Dec. Remaining Rs 500." Neutral wording, always includes amount and date, no guilt language, so it reads as a statement and not a collections nag (matches the "exact amount and date" guidance above). Also used as `ShareParams.text` caption alongside the image.

**Files:** new `lib/features/shared/receipt/` (receipt_card.dart, receipt_data.dart with pure builders from RecordRow+payments / Project+payments, receipt_share.dart for capture+share, receipt_text.dart); add Share action to loan_detail_page.dart, project_detail_page.dart, and instalment rows via `CircleIconButton` in `LargeTitleScaffold`. Group expenses/settlements later via same card. "Everything" is too broad: start with loan + project + instalment; person page already shares text. No schema change, no manifest change (share_plus ships its FileProvider; verify the existing `<queries>` block does not need additions on Android 11+, which is a guess to check on device).

**Conventions:** no SnackBar; after share, island `showInfo`. Add CHANGELOG entry; privacy-policy needs no change (nothing sent to a server).

## 5. Solved when
1. Loan detail and project detail each have a Share action opening a preview drawer.
2. Share image produces a PNG about 1080 px wide; opens in WhatsApp as an image with caption.
3. Loan receipt shows direction, counterparty, principal, each instalment (date, amount), paid, remaining, due date; matches `loanOutstanding`.
4. Project receipt shows name, total, payments with dates, remaining; "project 1000, paid 500, remaining 500" case matches.
5. Pure-function tests (in-memory DB) for receipt data and text, including settled loan, over-paid loan, zero instalments, 0-decimal PKR and 2-decimal USD.
6. Widget test renders the card at 1.3x text with Urdu name and a long name without overflow; golden or capture returns non-empty PNG.
7. design_guard_test and palette tests pass; receipt contains no "successful" wording and no bank TID field.
8. Text fallback shares via share sheet and carries amount and date.

## 6. Work split
**MANUAL (owner):** approve receipt wording and anti-fraud stance; choose receipt visual (logo/mark, footer text); test on a real device with WhatsApp (image quality, Urdu name rendering, share sheet); decide whether notes appear by default; decide whether a payment-method/reference field is wanted (would need a schema bump, I advise against).
**AUTONOMOUS:** receipt data builders and text, receipt card widget, capture+share helper, preview drawer, wiring to loan/project/instalment screens, tests, CHANGELOG, optional emulator screenshot via tool/ui_tour.sh.

## 7. Effort and risks
**Effort: M** (L if extended to every screen). Risks: (a) Urdu fallback font look; (b) `toImage` on a card taller than the screen, so build the receipt at natural height inside a `SingleChildScrollView`-free box and keep it mounted; (c) Impeller/glass drawer behind the preview should not be captured: capture only the inner RepaintBoundary; (d) fake-receipt misuse (mitigated by wording); (e) lack of evidence on recipient reaction. Pushbacks: do not clone Easypaisa; "share on everything" should be phased; skip the `screenshot` package.
