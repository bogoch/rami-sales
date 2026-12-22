import 'package:flutter/material.dart';

import '../catalog.dart';
import '../quick_add.dart';
import '../ui.dart';
import '../voice.dart';

/// "הוספה" in store mode: something seen on the way that isn't on the list. One tap on a product (or Enter, for
/// words) puts it in the cart; its card offers "רק לרשימה" and "בטל". Stays open for the next one.
Future<void> showStoreAddSheet(
  BuildContext context, {
  required List<Product> Function(String q) search,
  required Widget Function(Product p, VoidCallback onTap) tile,
  required Future<QuickResult> Function(Product) onProduct,
  required Future<QuickResult> Function(String) onText,
  Listenable? prices,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      builder: (_) => _StoreAddSheet(search: search, tile: tile, onProduct: onProduct, onText: onText, prices: prices),
    );

class _StoreAddSheet extends StatefulWidget {
  final List<Product> Function(String q) search;
  final Widget Function(Product p, VoidCallback onTap) tile;
  final Future<QuickResult> Function(Product) onProduct;
  final Future<QuickResult> Function(String) onText;
  final Listenable? prices;
  const _StoreAddSheet(
      {required this.search, required this.tile, required this.onProduct, required this.onText, this.prices});

  @override
  State<_StoreAddSheet> createState() => _StoreAddSheetState();
}

class _StoreAddSheetState extends State<_StoreAddSheet> {
  final _ctl = TextEditingController();
  final _focus = FocusNode();
  final _log = QuickLog();
  String _q = '';

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    _log.dispose();
    super.dispose();
  }

  /// The field is empty again at once, with the keyboard still open, and the card shows under it.
  Future<void> _took(Future<QuickResult> Function() add) async {
    Haptics.commit();
    _ctl.clear();
    setState(() => _q = '');
    _focus.requestFocus();
    final r = await add();
    if (mounted) _log.add(r);
  }

  void _text(String v) {
    final name = v.trim();
    if (name.isNotEmpty) _took(() => widget.onText(name));
  }

  Future<void> _voice(BuildContext context) async {
    final t = await listenOnce(context);
    if (t == null || !mounted) return;
    _ctl.text = t;
    setState(() => _q = t);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FractionallySizedBox(
      heightFactor: 0.92,
      // messages (no microphone) show here and not behind the sheet; it also makes room for the keyboard
      child: ScaffoldMessenger(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Builder(
            builder: (context) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _ctl,
                  focusNode: _focus,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  // Enter adds and leaves the keyboard open for the next one; on an empty field it closes it
                  onEditingComplete: () {
                    if (_ctl.text.trim().isEmpty) _focus.unfocus();
                  },
                  onSubmitted: _text,
                  onChanged: (v) => setState(() => _q = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'מה לקחתם?',
                    prefixIcon: const Icon(Icons.add_shopping_cart_rounded),
                    suffixIcon: _q.isEmpty
                        ? IconButton(
                            tooltip: 'הוספה בקול',
                            icon: const Icon(Icons.mic_none_rounded),
                            onPressed: () => _voice(context))
                        : IconButton(
                            tooltip: 'הוסף וסמן',
                            icon: const Icon(Icons.keyboard_return_rounded),
                            onPressed: () => _text(_ctl.text)),
                    filled: true,
                    fillColor: cs.surfaceContainerHigh,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: Listenable.merge([_log, widget.prices]),
                  builder: (context, _) => _q.isEmpty ? _cards(context) : _suggestions(),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _suggestions() => ListView(
        physics: kScrollPhysics,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          ListTile(
            leading: const Icon(Icons.edit_note_rounded),
            title: Text('הוסף "$_q"'),
            subtitle: const Text('בלי לבחור מוצר מסוים'),
            onTap: () => _text(_q),
          ),
          if (_q.length >= 2)
            for (final p in widget.search(_q)) widget.tile(p, () => _took(() => widget.onProduct(p))),
        ],
      );

  /// What was just added, newest first.
  Widget _cards(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListView(
      physics: kScrollPhysics,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        if (_log.results.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
            child: Text('ראיתם משהו שלא ברשימה? כתבו או אמרו מה לקחתם, והוא יתווסף וגם יסומן בעגלה.',
                textAlign: TextAlign.center, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          ),
        for (final r in _log.results)
          Padding(
            key: ObjectKey(r),
            padding: const EdgeInsets.only(bottom: 8),
            child: QuickRise(
              child: QuickCard(
                result: r,
                onAction: (a) {
                  Haptics.commit();
                  _log.run(r, a);
                },
              ),
            ),
          ),
      ],
    );
  }
}
