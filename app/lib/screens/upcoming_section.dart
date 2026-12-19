import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../ui.dart';
import '../upcoming.dart';
import 'deal_card.dart';

/// "מתחיל בקרוב" on the deals tab: promos that start in the next few days, in the usual deal cards.
/// Shows up to [_preview] until "עוד" is tapped; the header folds it away, and that is remembered.
class UpcomingSection extends StatefulWidget {
  final List<Deal> deals; // already filtered and sorted (upcomingToShow); not built when empty
  final DateTime dataDate;
  final String storeName;
  final void Function(Deal d) onAdd;
  const UpcomingSection(
      {super.key, required this.deals, required this.dataDate, required this.storeName, required this.onAdd});

  @override
  State<UpcomingSection> createState() => _UpcomingSectionState();
}

class _UpcomingSectionState extends State<UpcomingSection> {
  static const _prefKey = 'upcomingFolded';
  static const _preview = 3;
  bool _folded = false;
  bool _all = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted && p.getBool(_prefKey) == true) setState(() => _folded = true);
    });
  }

  void _toggle() {
    Haptics.select();
    setState(() => _folded = !_folded);
    SharedPreferences.getInstance().then((p) => p.setBool(_prefKey, _folded));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final list = widget.deals;
    final shown = _all ? list : list.take(_preview).toList();
    final soonest = daysUntilStart(list.first, now) ?? 1;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          button: true,
          expanded: !_folded,
          child: InkWell(
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
              child: Row(children: [
                Text('מתחיל בקרוב', style: display(context, 19, weight: FontWeight.w700)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    // folded, the header still says what's waiting
                    _folded
                        ? '${list.length} ${list.length == 1 ? 'מבצע' : 'מבצעים'} · ${startsWhen(soonest, list.first.start!)}'
                        : '${list.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                AnimatedRotation(
                  turns: _folded ? 0 : 0.5,
                  duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Icon(Icons.expand_more_rounded, color: cs.onSurfaceVariant),
                ),
              ]),
            ),
          ),
        ),
        AnimatedSize(
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: AlignmentDirectional.topStart,
          child: _folded
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(children: [
                    for (final d in shown)
                      DealCard(
                        deal: d,
                        dataDate: widget.dataDate,
                        storeName: widget.storeName,
                        onAdd: () => widget.onAdd(d),
                        startLabel: startsTag(daysUntilStart(d, now) ?? 1, d.start!),
                      ),
                    if (list.length > _preview)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: () {
                            Haptics.select();
                            setState(() => _all = !_all);
                          },
                          child: Text(_all ? 'פחות' : 'עוד ${list.length - _preview}'),
                        ),
                      ),
                  ]),
                ),
        ),
      ]),
    );
  }
}
