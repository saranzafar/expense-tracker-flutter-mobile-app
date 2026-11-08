# 03 · Remove the mascot (Xpy)

**Goal:** delete the pixel cat completely, so that nothing is left behind in the
code, the tokens, the tests or the docs.

**Branch:** `phase/03-remove-mascot`. This phase is independent of Phases 1–2 and
can merge in any order.

## Why it's cheap

The cat is wired into only two places: the theme tokens and one widget slot on
Home. No test, asset, onboarding screen or splash uses it. It is also the most
expensive thing on Home. Its controller repeats forever, `shouldRepaint => true`,
and it builds a new `TextPainter` on every paint. Deleting it is a performance
fix as well.

## Steps

1. Delete `lib/features/mascot/` (`mascot_companion.dart`, `pixel_cat.dart`).
2. Edit `lib/features/home/ui/home_page.dart`:
   - Remove the import at line 16.
   - Remove the `FadeIn(delay: AppMotion.staggerDelay(2), child: const MascotCompanion())`
     at lines 112–115, and the `SizedBox` gap before it.
   - Shift the later `staggerDelay(n)` indexes down by one, so the cascade
     has no hole.
   - Change the comment at line 443 that mentions "PixelCat".
3. Edit `lib/core/theme.dart`:
   - Remove `DarkTuning.mascotAlpha` and its doc comment (lines 117–125).
   - Remove `LightTuning.mascotAlpha` (159–160).
   - Remove `AppPalette.mascotBody` everywhere: the constructor parameter, the
     field, the derived value, `copyWith` and `lerp` (204, 237–239, 342–348,
     399, 429, 464).
4. In `test/palette_contrast_test.dart`, remove any pair that references
   `mascotBody`. Then run the test to confirm that "light mode must not move"
   still holds.
5. Run `grep -rni "mascot\|pixelcat\|xpy" lib test` to confirm nothing is left.

## The empty slot on Home

For now, leave it out. Don't fill it with something made up. Phase 9 puts the
**Groups summary card** there ("You're owed ₹800 across 2 groups"). A signed-out
user sees nothing in that position.

## Docs

- `README.md`: remove the Xpy paragraph (line 73) and the `mascot (Xpy)` entry
  in the architecture tree (line 94).
- `CLAUDE.md`: remove the `features/mascot/` line from the Layout section, and the
  `mascotBody` mention from the Design system section. Keep the lesson about
  opaque `accentSoft`. It is still true without the cat.
- `CHANGELOG.md`: add an Unreleased → **Removed** entry, "The Xpy mascot on
  Home". Leave the v1.0.2 history entry as it is.

## Exit criteria

- [ ] The grep in step 5 returns nothing.
- [ ] `flutter analyze` is clean and `flutter test` is green.
- [ ] On the emulator, the Home entry stagger has no gap or jump in light and dark.
