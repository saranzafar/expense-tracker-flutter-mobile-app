# 2.1 notes: Share + receipts (R-D)

## (a) CHANGELOG lines

**Added**
- Share a statement from a loan, a project, or any single instalment or payment. A preview shows the card first, then Share image or Share text.
- The statement is a fixed light card with the direction ("You owe me" / "I owe you" / "Project statement"), the name, the total, each instalment with its date, paid, remaining, due date, issue date and a short reference. Urdu names read right-to-left while amounts stay left-to-right.
- Swipe an instalment right, or long-press it, to share the statement as of that instalment.

## (b) CLAUDE.md paragraphs to add

Under Layout, add to the `features/shared/` line: `receipt/` (statement card, data, text, capture and share).

Add after "Settling up":

> **Statements and sharing (`features/shared/receipt/`).** Loan detail, project detail and each instalment row open `showReceiptPreview`, a FamilyDrawer with the statement card, a note that real amounts are shown even when "Hide amounts" is on, and Share image / Share text. `ReceiptData.loan` / `ReceiptData.project` (pure, `receipt_data.dart`) own all the arithmetic; `receiptText` and `ReceiptCard` only render it, so image and text cannot disagree. Passing `focusPaymentId` cuts the statement at that instalment. Remaining uses `loanOutstanding`. The card is always `AppPalette.of(Brightness.light)` at a fixed `kReceiptWidth` (360) and ignores the user's text scale; the accent rule and mark read `palette.brand`, so they follow the palette. The image is rendered offscreen in the root overlay (`captureReceiptPng`) at pixelRatio 3 (1080 px), written to the temp dir as `statement-<ref>.png`, and shared with `receiptText` as the caption. **Wording rule: never "successful", never a transaction id.** The reference is 8 characters of the row's uuid. Loan description is included; instalment notes never are. Names take their own direction via `Bidi.detectRtlDirectionality`; amounts sit under an LTR `Directionality`; the text version wraps RTL names in Unicode isolates. Locked by `test/receipt_test.dart` and `test/receipt_card_test.dart`.

## (c) docs/decisions.md rows

| Decision | Why |
| --- | --- |
| Statement, not receipt: no "successful", no TID, footer "Not a bank transaction" | Fake payment-slip generators are a known fraud tool in Pakistan. The card must not look like one. |
| Card always light, fixed 360 wide, ignores text scale | A shared image must look the same on the recipient's phone. |
| Instalment notes excluded from the card and text | They are often private. The loan's own description is included. |
| Offscreen capture in the root overlay, not the preview | The preview is scaled to fit the drawer. Capturing it would change the image size with the screen. |

## (d) Privacy / data safety

Nothing is sent to any server. The image and text go only to the app the user picks in the system share sheet. The card shows real amounts regardless of "Hide amounts" (the preview says so). No change needed to the privacy policy or Play data safety. The temp PNG is overwritten on the next share and cleared by the OS cache.

## (e) Manual steps for the owner

- Approve the wording ("Statement", "You owe me" / "I owe you", footer).
- On a real phone: share the image to WhatsApp, check it opens as an image with the caption, and check how an Urdu name renders (Inter has no Urdu glyphs, so Android falls back to its system Urdu font). Bundle a font only if it looks wrong.
- Check the share sheet on Android 11+ (share_plus ships its own FileProvider; not verified on a device).

## (f) Not done, and why

- No emulator run (reserved for the lead). The preview drawer was tested via its body widget, not through the real share sheet.
- "Share on everything" is phased: only loans, projects and instalments, per the PRD.
- No toggle for including notes; chose the safe default instead.
- The accent is `palette.brand` (lime today). If the palette engineer renames or removes `brand`, the two uses in `receipt_card.dart` (rule and mark) need to follow.
- Success feedback after sharing is not shown on the island: the share sheet returns before we know whether the user sent anything. Only the failure ("Couldn't make the image") is shown.
