import 'package:flutter/material.dart';

import 'shopping.dart';
import 'ui.dart';

/// A slim line while the shared list can't reach the family: nothing is lost, it is just waiting.
/// Takes no room when the list isn't shared or is in step.
class SyncStrip extends StatelessWidget {
  /// What the person does on this screen: "הסימונים" in the shop, "השינויים" on the list.
  final String what;
  const SyncStrip({super.key, required this.what});

  @override
  Widget build(BuildContext context) {
    final sl = ShoppingList.instance;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: sl,
      builder: (context, _) => AnimatedSize(
        duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: !sl.outOfReach
            ? const SizedBox(width: double.infinity)
            : Semantics(
                liveRegion: true,
                container: true,
                child: Container(
                  width: double.infinity,
                  color: cs.surfaceContainerHighest, // neutral: it is not a mistake to fix
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    Icon(Icons.cloud_off_rounded, size: 18, color: cs.onSurface),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(sl.syncBlocked ? '${sl.syncError}' : '${sl.syncError}. $what נשמרים ויישלחו כשתחזור',
                          style: TextStyle(color: cs.onSurface, fontSize: 13)),
                    ),
                  ]),
                ),
              ),
      ),
    );
  }
}
