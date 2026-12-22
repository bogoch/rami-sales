import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'background.dart';
import 'models.dart';
import 'safe_load.dart';
import 'ui.dart';
import 'watch.dart';

/// Local flags, about this install only (not in backups): the system dialog was shown from the app, the
/// one-time offer on the list was shown, and the day the list was first opened.
const notifyAskedKey = 'notifyAsked', notifyOfferedKey = 'notifyOffered', notifyListSinceKey = 'notifyListSince';

/// Whether the phone lets the app send notifications, and the ways to change that.
class NotifyPermission extends ChangeNotifier {
  static NotifyPermission instance = NotifyPermission();

  final Future<bool?> Function() _allowed;
  final Future<bool> Function() _request;
  final Future<void> Function() _openSettings;
  NotifyPermission({
    Future<bool?> Function() allowed = notificationsAllowed,
    Future<bool> Function() request = requestNotificationPermission,
    Future<void> Function() openSettings = openNotificationSettings,
  })  : _allowed = allowed,
        _request = request,
        _openSettings = openSettings;

  /// True only when the phone said so; not knowing (web, an error) is not "blocked".
  bool blocked = false;

  /// The system dialog was already shown once. It may never show again, so the way on is the phone's settings.
  bool asked = false;

  Future<void> refresh() async {
    final p = await SharedPreferences.getInstance();
    bool? ok;
    try {
      ok = await _allowed();
    } catch (_) {}
    blocked = ok == false;
    asked = loadOr(notifyAskedKey, null, () => p.getBool(notifyAskedKey)) ?? false;
    notifyListeners();
  }

  /// Shows the system dialog (Android itself skips it when already allowed, or refused for good).
  Future<void> ask() async {
    await (await SharedPreferences.getInstance()).setBool(notifyAskedKey, true);
    try {
      await _request();
    } catch (_) {
      // a request is already open, or there is no such permission here
    }
    await refresh();
  }

  /// The button beside "blocked": asks, or opens the phone's settings when asking can't help.
  Future<void> fix() async {
    if (!asked) {
      // An answer faster than a person can tap means no dialog came up: refused for good before we kept track,
      // or turned off by hand.
      var instant = true;
      final timer = Timer(const Duration(milliseconds: 500), () => instant = false);
      await ask();
      timer.cancel();
      if (!blocked || !instant) return;
    }
    try {
      await _openSettings();
    } catch (_) {}
  }

  /// Whether to offer reminders on the list now. True at most once per install, on a later day than the first
  /// time the list was opened, and only if nobody was asked before and the reminders are on in the app.
  Future<bool> takeOffer({required bool hasList, DateTime? now}) async {
    now ??= DateTime.now();
    final p = await SharedPreferences.getInstance();
    final since = DateTime.tryParse(loadOr(notifyListSinceKey, null, () => p.getString(notifyListSinceKey)) ?? '');
    if (since == null) {
      await p.setString(notifyListSinceKey, now.toIso8601String());
      return false;
    }
    if (!hasList || calendarDays(since, now) < 1) return false;
    if (loadOr(notifyOfferedKey, null, () => p.getBool(notifyOfferedKey)) == true) return false;
    final wl = Watchlist.instance;
    if (wl.mode == NotifyMode.off || loadOr('weeklySummary', null, () => p.getBool('weeklySummary')) == false) {
      return false;
    }
    // following a word or a category always asked, also before the flag existed
    if (wl.items.any((w) => w.type != 'product')) return false;
    await refresh();
    if (!blocked || asked) return false;
    await p.setBool(notifyOfferedKey, true);
    return true;
  }
}

/// A quiet line under a reminder setting while the phone blocks notifications, with the way to allow them.
/// Takes no room otherwise. Checks again when the user comes back to the app.
class NotifyBlockedLine extends StatefulWidget {
  final String text;
  const NotifyBlockedLine(this.text, {super.key});

  @override
  State<NotifyBlockedLine> createState() => _NotifyBlockedLineState();
}

class _NotifyBlockedLineState extends State<NotifyBlockedLine> with WidgetsBindingObserver {
  final _perm = NotifyPermission.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _perm.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _perm.refresh();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _perm,
        builder: (context, _) {
          if (!_perm.blocked) return const SizedBox.shrink();
          final muted = Theme.of(context).colorScheme.onSurfaceVariant;
          return Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.notifications_off_outlined, size: 18, color: muted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: muted)),
                  TextButton(
                    // the label starts under the text above it
                    style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48), padding: const EdgeInsetsDirectional.only(end: 12)),
                    onPressed: () {
                      Haptics.select();
                      _perm.fix();
                    },
                    child: Text(_perm.asked ? 'להגדרות הטלפון' : 'לאשר התראות'),
                  ),
                ]),
              ),
            ]),
          );
        },
      );
}

/// The one-time offer on the list. [onClose] runs on either answer, before the system dialog.
class NotifyOffer extends StatelessWidget {
  final VoidCallback onClose;
  const NotifyOffer({super.key, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 2, 0, 8),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 4),
      decoration:
          BoxDecoration(border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('להזכיר לכם לפני הקנייה?', style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          'ביום חמישי נכתוב מה מהרשימה במבצע, ונגיד כשמבצע על משהו מהרשימה עומד להיגמר.',
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(alignment: WrapAlignment.end, spacing: 4, children: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: cs.onSurfaceVariant),
              onPressed: () {
                Haptics.select();
                onClose();
              },
              child: const Text('לא, תודה'),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () {
                Haptics.commit();
                onClose();
                NotifyPermission.instance.fix(); // the card won't return, so a yes must lead somewhere even with no dialog
              },
              child: const Text('כן, להזכיר'),
            ),
          ]),
        ),
      ]),
    );
  }
}
