import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../household_invite.dart';
import '../shopping.dart';
import '../ui.dart';

/// [invite]: a message or a code that was pasted elsewhere, to join with.
void showHouseholdSheet(BuildContext context, {String? invite}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: HouseholdSheet(invite: invite),
      ),
    );

/// Sharing the list with the family: join with a code, create a shared list, invite others, stop sharing.
class HouseholdSheet extends StatefulWidget {
  final String? invite;
  const HouseholdSheet({super.key, this.invite});

  @override
  State<HouseholdSheet> createState() => _HouseholdSheetState();
}

class _HouseholdSheetState extends State<HouseholdSheet> {
  final _name = TextEditingController(text: ShoppingList.instance.me);
  late final _code = TextEditingController(text: _invited);
  bool _busy = false;
  bool _copied = false;
  String? _err;

  /// Just the code when there is one, so it's clear that it was found.
  String get _invited => switch (widget.invite) { null => '', final t => householdCodeIn(t) ?? t };

  ShoppingList get sl => ShoppingList.instance;

  static const _wide = Size.fromHeight(48);

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  /// Runs [f]; true when it worked, otherwise the reason is shown.
  Future<bool> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _err = null;
    });
    var ok = false;
    try {
      await f();
      ok = true;
    } catch (e) {
      _err = householdError(e);
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  /// Asks for the name once, before the first shared list. False = the person backed out.
  Future<bool> _askName() async {
    if (sl.me.isNotEmpty) return true;
    var name = '';
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('איך קוראים לך?'),
        content: TextField(
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'השם שלך', helperText: 'יופיע ליד מה שהוספת', helperMaxLines: 3),
          onChanged: (s) => name = s,
          onSubmitted: (s) => Navigator.pop(ctx, s),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('דילוג')),
          FilledButton(onPressed: () => Navigator.pop(ctx, name), child: const Text('המשך')),
        ],
      ),
    );
    if (v == null || !mounted) return false;
    await sl.setMe(v);
    _name.text = sl.me;
    return mounted;
  }

  Future<void> _create() async {
    if (_busy || !await _askName()) return;
    await _run(sl.createHousehold);
  }

  Future<void> _join() async {
    if (_busy) return;
    final code = householdCodeIn(_code.text);
    if (code == null) {
      setState(() => _err = _code.text.trim().isEmpty
          ? 'הדביקו כאן את ההודעה שקיבלתם'
          : 'לא מצאתי קוד אחד ברור. הדביקו רק את הקוד: 12 אותיות ומספרים באנגלית');
      return;
    }
    if (!await _askName()) return;
    var keep = true;
    final n = sl.openCount;
    if (n > 0) {
      final v = await _askKeep(n);
      if (v == null || !mounted) return;
      keep = v;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (!await _run(() => sl.joinHousehold(code, keepMine: keep)) || !messenger.mounted) return;
    Haptics.commit();
    // the sheet may have been closed while waiting: a pop would then remove the screen under it
    if (route?.isCurrent ?? false) navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(persist: false, content: Text('הצטרפתם לרשימה המשפחתית')));
  }

  /// This phone already has a list: add it to the family's, or drop it. Null = not joining after all.
  Future<bool?> _askKeep(int n) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(n == 1 ? 'להוסיף גם את הפריט שברשימה שלך?' : 'להוסיף גם את $n הפריטים שברשימה שלך?'),
          content: Text(n == 1
              ? 'אפשר לצרף אותו לרשימה של המשפחה. אם לא, הוא יימחק מהטלפון הזה.'
              : 'אפשר לצרף אותם לרשימה של המשפחה. אם לא, הם יימחקו מהטלפון הזה.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('לא, למחוק')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('להוסיף')),
          ],
        ),
      );

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('להפסיק לשתף בטלפון הזה?'),
        content: const Text('הרשימה תישאר כאן, אבל לא תתעדכן יותר עם שאר הבית.\n\n'
            'כדי לחזור, אפשר לבקש שישלחו שוב את הקוד מטלפון אחר במשפחה.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ביטול')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('להפסיק לשתף')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _code.text = _invited; // came with an invite to another list: joining it is the next step
    _copied = false;
    await _run(sl.leaveHousehold);
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    // show just the code when there is one, so it's clear that it was found
    setState(() {
      _code.text = householdCodeIn(text) ?? text;
      _err = null;
    });
  }

  void _sendInvite(String code) {
    Haptics.commit();
    launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(householdInvite(code))}'),
        mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final code = sl.household;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('רשימה משותפת לבית', style: display(context, 22, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('כולם רואים ועורכים את אותה רשימה, והשינויים מופיעים אצל כולם תוך כמה שניות.', style: tt.bodySmall),
        const SizedBox(height: 20),
        if (code != null) ..._shared(code, tt) else ..._notShared(tt),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(liveRegion: true, child: Text(_err!, style: TextStyle(color: cs.error))),
          ),
      ]),
    );
  }

  List<Widget> _shared(String code, TextTheme tt) => [
        if (widget.invite != null && _invited != code) ...[
          Text(
            'ההזמנה שהדבקתם היא לרשימה אחרת. כדי לעבור אליה, לחצו למטה על "הפסק לשתף בטלפון הזה" ואז על "הצטרפות".',
            style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: _wide),
          icon: const Icon(Icons.send_rounded),
          label: const Text('שליחה בוואטסאפ'),
          onPressed: () => _sendInvite(code),
        ),
        const SizedBox(height: 6),
        Text('הודעה מוכנה למשפחה, עם הקוד והסבר איך מצטרפים.', style: tt.bodySmall),
        const SizedBox(height: 16),
        Text('קוד הבית:', style: tt.titleSmall),
        Row(children: [
          Expanded(
            child: SelectableText(code,
                textDirection: TextDirection.ltr, style: display(context, 24, weight: FontWeight.w700)),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 18),
            label: Semantics(liveRegion: true, child: Text(_copied ? 'הועתק' : 'העתקה')),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              Haptics.commit();
              setState(() => _copied = true);
            },
          ),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          onChanged: sl.setMe,
          decoration: const InputDecoration(labelText: 'השם שלך (יופיע ליד מה שהוספת)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        Text('אבד טלפון? מפסיקים לשתף ויוצרים רשימה חדשה עם קוד חדש, ושאר הבית מצטרפים אליה.', style: tt.bodySmall),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: _busy ? null : _leave,
          child: const Text('הפסק לשתף בטלפון הזה'),
        ),
      ];

  List<Widget> _notShared(TextTheme tt) => [
        Text('קיבלתם הודעה עם קוד?', style: tt.titleSmall),
        const SizedBox(height: 8),
        TextField(
          controller: _code,
          // several lines: a one-line field drops the line breaks of a pasted message and glues the code to the text
          minLines: 1,
          maxLines: 3,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => _join(),
          decoration: InputDecoration(
            hintText: 'הדביקו כאן את כל ההודעה',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(tooltip: 'הדבקה', icon: const Icon(Icons.content_paste_rounded), onPressed: _paste),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: _wide),
          icon: const Icon(Icons.group_rounded),
          label: const Text('הצטרפות'),
          onPressed: _busy ? null : _join,
        ),
        const SizedBox(height: 24),
        Text('עוד אין לכם רשימה משותפת?', style: tt.titleSmall),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: _wide),
          icon: const Icon(Icons.group_add_rounded),
          label: const Text('יצירת רשימה משותפת'),
          onPressed: _busy ? null : _create,
        ),
      ];
}
