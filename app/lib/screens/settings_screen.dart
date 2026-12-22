import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../aisle_order.dart';
import '../backup.dart';
import '../club_card.dart';

import '../data.dart';
import '../models.dart';
import '../notify_permission.dart';
import '../settings.dart';
import '../ui.dart';
import '../updater.dart';
import 'store_picker.dart';

class SettingsScreen extends StatelessWidget {
  final Settings settings;
  final Api api;
  final List<ProductCategory> categories;
  final Updater updater;
  const SettingsScreen(
      {super.key, required this.settings, required this.api, required this.categories, required this.updater});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([settings, updater, AisleOrder.instance]),
      builder: (context, _) {
        final s = settings;
        final tt = Theme.of(context).textTheme;
        final groups = <String, List<ProductCategory>>{};
        for (final c in categories) {
          groups.putIfAbsent(c.group, () => []).add(c);
        }
        return Scaffold(
          appBar: AppBar(title: const Text('הגדרות')),
          body: ListView(
            physics: kScrollPhysics,
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              ListTile(
                leading: const Icon(Icons.store),
                title: const Text('הסניפים שלי'),
                subtitle: Text(s.myStores.map((m) => m.name).join(' · ')),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(FluidRoute(
                  builder: (_) => StorePicker(settings: s, api: api),
                )),
              ),
              ListTile(
                leading: const Icon(Icons.credit_card_rounded),
                title: const Text('מספר מועדון'),
                subtitle: s.clubNumber.isEmpty
                    ? const Text('לא חובה · יוצג בקופה במצב סופר')
                    : Text(groupDigits(s.clubNumber),
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => _editClubNumber(context, s),
              ),
              AisleOrderTile(aisle: AisleOrder.instance),
              const Divider(),
              _Section('מה נחשב "מבצע טוב"'),
              ListTile(
                title: Text('הנחה של לפחות ${s.minPct.round()}%'),
                subtitle: Slider(
                  value: s.minPct,
                  min: 10,
                  max: 80,
                  divisions: 14,
                  label: '${s.minPct.round()}%',
                  onChanged: (v) {
                    if (v.round() != s.minPct.round()) Haptics.select();
                    s.setThresholds(pct: v);
                  },
                ),
              ),
              ListTile(
                title: Text(s.minSave == 0 ? 'בלי מינימום חיסכון בשקלים' : 'חיסכון של לפחות ₪${s.minSave.round()}'),
                subtitle: Slider(
                  value: s.minSave,
                  min: 0,
                  max: 20,
                  divisions: 20,
                  label: '₪${s.minSave.round()}',
                  onChanged: (v) {
                    if (v.round() != s.minSave.round()) Haptics.select();
                    s.setThresholds(save: v);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('מבצע צריך לעבור את שני התנאים כדי להופיע.', style: tt.bodySmall),
              ),
              const Divider(),
              _Section('להסתיר מבצעים מסוג'),
              for (final e in hideableTags.entries)
                SwitchListTile(
                  title: Text(e.value),
                  value: s.hiddenTags.contains(e.key),
                  onChanged: (v) {
                    Haptics.select();
                    s.toggleTag(e.key, v);
                  },
                ),
              if (s.hiddenDeals.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.visibility_rounded),
                  title: Text('הצג שוב ${s.hiddenDeals.length} מבצעים שהסתרתי'),
                  onTap: () {
                    Haptics.commit();
                    s.clearHiddenDeals();
                  },
                ),
              const Divider(),
              _Section('קטגוריות להסתרה'),
              if (categories.isEmpty)
                const ListTile(title: Text('הקטגוריות ייטענו אחרי שהמבצעים ייטענו')),
              for (final g in groups.entries)
                ExpansionTile(
                  title: Text(g.key),
                  subtitle: Text(_hiddenSummary(g.value, s)),
                  children: [
                    for (final c in g.value)
                      CheckboxListTile(
                        title: Text(c.name),
                        value: s.hiddenCats.contains(c.id),
                        onChanged: (v) {
                          Haptics.select();
                          s.toggleCat(c.id, v ?? false);
                        },
                      ),
                  ],
                ),
              const Divider(),
              _Section('התראות'),
              const _ReminderSwitch(
                prefKey: 'weeklySummary',
                title: 'סיכום ביום חמישי',
                subtitle: 'לפני הקנייה של סוף השבוע: מה מהרשימה במבצע, ומה חדש השבוע',
              ),
              const Divider(),
              _Section('גיבוי'),
              ListTile(
                leading: const Icon(Icons.content_copy_rounded),
                title: const Text('העתקת גיבוי'),
                subtitle: const Text('הגדרות, סניפים, מעקבים ורשימה. הדבק אותו לעצמך בוואטסאפ או בפתקים'),
                onTap: () => _copyBackup(context),
              ),
              ListTile(
                leading: const Icon(Icons.restore_rounded),
                title: const Text('שחזור מגיבוי'),
                subtitle: const Text('אחרי התקנה מחדש או בטלפון חדש'),
                onTap: () => _restoreBackup(context, s),
              ),
              const Divider(),
              _Section('אודות'),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: Text('גרסה $kVersionName'),
                subtitle: Text(updater.checking
                    ? 'בודק עדכונים…'
                    : updater.available != null
                        ? 'גרסה ${updater.available!.name} זמינה'
                        : (updater.lastError ?? 'הנתונים מגיעים מקבצי השקיפות של רמי לוי ומתעדכנים כמה פעמים ביום')),
                trailing: updater.available != null
                    ? FilledButton(
                        onPressed: () => showUpdateSheet(context, updater.available!),
                        child: const Text('עדכן'),
                      )
                    : TextButton(
                        onPressed: updater.checking || !updater.supported
                            ? null
                            : () async {
                                final r = await updater.check(force: true);
                                if (r == null && updater.lastError == null && context.mounted) {
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(const SnackBar(content: Text('יש לך את הגרסה האחרונה')));
                                }
                              },
                        child: const Text('בדוק עדכונים'),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _editClubNumber(BuildContext context, Settings s) async {
    final v = await showDialog<String>(context: context, builder: (_) => _ClubNumberDialog(initial: s.clubNumber));
    if (v == null) return;
    Haptics.commit();
    s.setClubNumber(v);
  }

  Future<void> _copyBackup(BuildContext context) async {
    final text = await exportBackup();
    await Clipboard.setData(ClipboardData(text: text));
    Haptics.commit();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('הגיבוי הועתק. הדבק אותו במקום שמור, למשל בצ׳אט עם עצמך')));
    }
  }

  Future<void> _restoreBackup(BuildContext context, Settings s) async {
    final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!context.mounted) return;
    final values = await showDialog<Map<String, Object>>(
      context: context,
      builder: (_) => _RestoreDialog(initial: clip.contains('rami-sales-backup') ? clip : ''),
    );
    if (values == null) return;
    await restoreBackup(values, s);
    Haptics.commit();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('הגיבוי שוחזר')));
    }
  }

  String _hiddenSummary(List<ProductCategory> cats, Settings s) {
    final n = cats.where((c) => s.hiddenCats.contains(c.id)).length;
    if (n == 0) return 'הכל מוצג';
    if (n == cats.length) return 'הכל מוסתר';
    return '$n מתוך ${cats.length} מוסתרות';
  }
}

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        // grey like the other screens' section labels; brand red stays for prices and actions
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
      );
}

/// Digits-only box for the club number. Returns the new value ('' to remove) or null on cancel.
class _ClubNumberDialog extends StatefulWidget {
  final String initial;
  const _ClubNumberDialog({required this.initial});

  @override
  State<_ClubNumberDialog> createState() => _ClubNumberDialogState();
}

class _ClubNumberDialogState extends State<_ClubNumberDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('מספר מועדון'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(20)],
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 22, letterSpacing: 1, fontFeatures: [FontFeature.tabularFigures()]),
          decoration: const InputDecoration(
            hintText: 'טלפון או מספר כרטיס',
            hintTextDirection: TextDirection.rtl,
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        const SizedBox(height: 8),
        Text('נשמר רק בטלפון הזה ובגיבוי', style: Theme.of(context).textTheme.bodySmall),
      ]),
      actions: [
        if (widget.initial.isNotEmpty)
          TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('מחק')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('ביטול')),
        FilledButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: const Text('שמור')),
      ],
    );
  }
}

/// Paste box for a backup. Returns the decoded values when the user confirms.
class _RestoreDialog extends StatefulWidget {
  final String initial;
  const _RestoreDialog({required this.initial});

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);
  Map<String, Object>? _values;
  String? _error;

  @override
  void initState() {
    super.initState();
    _parse(widget.initial);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _parse(String text) {
    setState(() {
      if (text.trim().isEmpty) {
        _values = null;
        _error = null;
        return;
      }
      try {
        _values = decodeBackup(text);
        _error = null;
      } on FormatException {
        _values = null;
        _error = 'זה לא נראה כמו גיבוי שלם של האפליקציה';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('שחזור מגיבוי'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _ctrl,
            onChanged: _parse,
            minLines: 3,
            maxLines: 5,
            textDirection: TextDirection.ltr,
            style: tt.bodySmall,
            decoration: InputDecoration(
              hintText: 'הדבק כאן את טקסט הגיבוי',
              hintTextDirection: TextDirection.rtl,
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_values != null) ...[
            const SizedBox(height: 12),
            Text('ישוחזרו: ${backupSummary(_values!)}', style: tt.bodyMedium),
            const SizedBox(height: 4),
            Text('מה שיש עכשיו באפליקציה יוחלף.', style: tt.bodySmall),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('ביטול')),
        FilledButton(
          onPressed: _values == null ? null : () => Navigator.pop(context, _values),
          child: const Text('שחזר'),
        ),
      ],
    );
  }
}

/// On/off switch for a reminder, stored straight in preferences (read by the background check). Default on.
/// Turning it on asks for the notification permission; while the phone blocks notifications it says so.
class _ReminderSwitch extends StatefulWidget {
  final String prefKey;
  final String title;
  final String subtitle;
  const _ReminderSwitch({required this.prefKey, required this.title, required this.subtitle});

  @override
  State<_ReminderSwitch> createState() => _ReminderSwitchState();
}

class _ReminderSwitchState extends State<_ReminderSwitch> {
  bool _on = true;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _on = p.getBool(widget.prefKey) ?? true);
    });
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SwitchListTile(
          title: Text(widget.title),
          subtitle: Text(widget.subtitle),
          value: _on,
          onChanged: (v) async {
            Haptics.select();
            setState(() => _on = v);
            await (await SharedPreferences.getInstance()).setBool(widget.prefKey, v);
            if (v) await NotifyPermission.instance.ask();
          },
        ),
        if (_on) const NotifyBlockedLine('אין אישור להתראות בטלפון, אז הסיכום לא יגיע.'),
      ]);
}

/// How store mode orders the rows: by where each product was picked up on earlier trips (with the department
/// as a fallback for new products), or by department only. Plus a reset of what was learned.
class AisleOrderTile extends StatelessWidget {
  final AisleOrder aisle;
  const AisleOrderTile({required this.aisle});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = tt.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final n = aisle.byProduct ? aisle.itemTripCount : aisle.tripCount;
    final learnedAny = aisle.trips.isNotEmpty || aisle.itemTrips.isNotEmpty;
    final status = aisle.byProduct
        ? (n == 0
            ? 'עד שתקנו במצב סופר, לפי מחלקות. אחר כך כל מוצר לפי המקום שבו לקחתם אותו.'
            : 'נלמד מ־$n קניות במצב סופר. מוצר חדש נכנס לפי המחלקה שלו.')
        : (aisle.isLearned ? 'סדר המחלקות נלמד מ־$n קניות במצב סופר.' : 'סדר המחלקות נלמד אחרי שתי קניות במצב סופר.');
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.route_outlined),
          const SizedBox(width: 16),
          Expanded(child: Text('סדר הרשימה במצב סופר', style: tt.titleMedium)),
          if (learnedAny)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () {
                final before = aisle.snapshot();
                aisle.reset();
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  persist: false,
                  content: const Text('הסדר שנלמד נמחק'),
                  action: SnackBarAction(label: 'בטל', onPressed: () => aisle.restore(before)),
                ));
              },
              child: const Text('איפוס'),
            ),
        ]),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('לפי מוצרים')),
            ButtonSegment(value: false, label: Text('לפי מחלקות')),
          ],
          selected: {aisle.byProduct},
          showSelectedIcon: false,
          onSelectionChanged: (v) {
            Haptics.select();
            aisle.setByProduct(v.first);
          },
        ),
        const SizedBox(height: 8),
        Text(status, style: muted),
      ]),
    );
  }
}
