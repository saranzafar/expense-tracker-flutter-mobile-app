import 'package:flutter/material.dart';

/// Iconography rules for the app.
///
/// > **Every icon is `Icons.*_rounded`.** The only exception is
/// > `Icons.*_outlined`, used exclusively as the *unselected* half of a
/// > selected/unselected pair (currently just the nav bar).
///
/// Material Symbols Rounded is the closest built-in family to SF Symbols —
/// round terminals, even optical weight. The default (sharp) and outlined
/// families are what make an app read as stock Material.
///
/// `test/icon_convention_test.dart` enforces this; it is what stops the app
/// drifting back to three families.
abstract final class AppIcons {
  // ── Navigation: the one legitimate outlined/filled pairing ──────────────
  static const homeOff = Icons.home_outlined;
  static const home = Icons.home_rounded;
  static const recordsOff = Icons.receipt_long_outlined;
  static const records = Icons.receipt_long_rounded;
  static const loansOff = Icons.handshake_outlined;
  static const loans = Icons.handshake_rounded;
  static const projectsOff = Icons.folder_outlined;
  static const projects = Icons.folder_rounded;
  static const groupsOff = Icons.groups_outlined;
  static const groups = Icons.groups_rounded;
  static const settingsOff = Icons.settings_outlined;
  static const settings = Icons.settings_rounded;
  static const activityOff = Icons.notes_outlined;
  static const activity = Icons.notes_rounded;
  static const moneyTabOff = Icons.account_balance_wallet_outlined;
  static const moneyTab = Icons.account_balance_wallet_rounded;
  static const split = Icons.call_split_rounded;

  // ── Domain ──────────────────────────────────────────────────────────────
  static const expense = Icons.arrow_upward_rounded;
  static const income = Icons.arrow_downward_rounded;
  static const loanGiven = Icons.handshake_rounded;
  static const loanTaken = Icons.arrow_circle_down_rounded;
  static const category = Icons.sell_rounded;
  static const money = Icons.payments_rounded;
  static const wallet = Icons.account_balance_wallet_rounded;
  static const calendar = Icons.calendar_today_rounded;

  // ── Actions ─────────────────────────────────────────────────────────────
  static const add = Icons.add_rounded;
  static const edit = Icons.edit_rounded;
  /// Outline weight is deliberate here — a solid trash reads as a warning.
  static const delete = Icons.delete_outline_rounded;
  static const close = Icons.close_rounded;
  static const check = Icons.check_rounded;
  static const checkCircle = Icons.check_circle_rounded;
  static const search = Icons.search_rounded;
  static const filter = Icons.tune_rounded;
  static const refresh = Icons.refresh_rounded;
  static const more = Icons.more_vert_rounded;
  static const chevron = Icons.chevron_right_rounded;
  static const back = Icons.arrow_back_rounded;
  static const undo = Icons.undo_rounded;
  static const dropdown = Icons.arrow_drop_down_rounded;
  static const openExternal = Icons.open_in_new_rounded;

  // ── Status / empty ──────────────────────────────────────────────────────
  static const noResults = Icons.search_off_rounded;
  static const noFilterMatch = Icons.folder_off_rounded;
  static const person = Icons.person_rounded;
  static const personOff = Icons.person_outline_rounded;
  static const info = Icons.info_rounded;
  static const error = Icons.error_rounded;
  static const lock = Icons.lock_rounded;
  static const visible = Icons.visibility_rounded;
  static const hidden = Icons.visibility_off_rounded;
  static const pets = Icons.pets_rounded;
  // ── Added by the token pass ─────────────────────────────────────────────
  static const lockOpen = Icons.lock_open_rounded;
  static const checkCircleOutline = Icons.check_circle_outline_rounded;
  // ── Added by the token pass ─────────────────────────────────────────────
  static const brightness6 = Icons.brightness_6_rounded;
  static const cloud = Icons.cloud_rounded;
  /// Line glyph for onboarding feature rows, next to [lockOutline].
  static const cloudOutline = Icons.cloud_outlined;
  static const infoOutline = Icons.info_outline_rounded;
  static const science = Icons.science_rounded;
  static const deleteSweep = Icons.delete_sweep_rounded;
  static const lightMode = Icons.light_mode_rounded;
  static const darkMode = Icons.dark_mode_rounded;
  static const brightnessAuto = Icons.brightness_auto_rounded;
  static const cloudSync = Icons.cloud_sync_rounded;
  static const cloudOff = Icons.cloud_off_rounded;
  static const cloudDone = Icons.cloud_done_rounded;
  static const errorOutline = Icons.error_outline_rounded;
  static const cloudDownload = Icons.cloud_download_rounded;
  static const cloudUpload = Icons.cloud_upload_rounded;
  // Local backup file: export, import, restore the previous copy.
  static const fileExport = Icons.file_upload_rounded;
  static const fileImport = Icons.file_download_rounded;
  static const history = Icons.history_rounded;
  static const lockOutline = Icons.lock_outline_rounded;
  static const code = Icons.code_rounded;
  static const workOutline = Icons.work_outline_rounded;
  static const cameraAlt = Icons.camera_alt_rounded;
  static const public = Icons.public_rounded;
  static const mailOutline = Icons.mail_outline_rounded;
  static const mail = Icons.mail_rounded;
  static const accountCircle = Icons.account_circle_rounded;
  static const terminal = Icons.terminal_rounded;
  // ── Groups ──────────────────────────────────────────────────────────────
  static const personAdd = Icons.person_add_rounded;
  static const groupAdd = Icons.group_add_rounded;
  static const qrCode = Icons.qr_code_rounded;
  static const qrScanner = Icons.qr_code_scanner_rounded;
  static const copy = Icons.content_copy_rounded;
  static const share = Icons.share_rounded;
  static const report = Icons.assessment_rounded;
  static const pdf = Icons.picture_as_pdf_rounded;
  static const swap = Icons.swap_horiz_rounded;
  static const arrowForward = Icons.arrow_forward_rounded;
  static const leave = Icons.logout_rounded;
  static const sync = Icons.sync_rounded;
  static const syncProblem = Icons.sync_problem_rounded;
  /// Money coming to you.
  static const owedToYou = Icons.call_received_rounded;
  /// Money you owe.
  static const youOwe = Icons.call_made_rounded;
  static const receipt = Icons.receipt_rounded;
  static const notifications = Icons.notifications_rounded;
  static const clock = Icons.schedule_rounded;
  static const backspace = Icons.backspace_rounded;
}

/// Icon size scale. Nothing outside this list.
///
/// Replaces the ad-hoc 10/14/16/18/20/22 sizes that were in use. Note these
/// are *glyph* sizes — container sizes belong to the widget (see `IconBadge`).
abstract final class AppIconSize {
  /// A status glyph set beside an 11pt caption (stat labels).
  static const double xxs = 10;

  /// Inline with caption text.
  static const double xs = 14;

  /// Dense trailing affordance (chevrons, clear buttons).
  static const double sm = 16;

  /// Icons inside small round buttons and sheet rows — between [sm] and [md].
  static const double dense = 18;

  /// Default: list rows, nav bar, badges.
  static const double md = 20;

  /// AppBar actions — Material's own default.
  static const double lg = 24;

  /// Feature badge.
  static const double xl = 32;

  /// Empty-state glyph.
  static const double empty = 40;
}
