import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'safe_load.dart';

/// Products the family doesn't want swapped (tapped in the draggable total). Kept on this phone.
final swapLocks = ValueNotifier<Set<String>>(const {});

const swapLocksKey = 'swapLocks';

Future<void> loadSwapLocks() async {
  final p = await SharedPreferences.getInstance();
  swapLocks.value = loadOr(swapLocksKey, <String>{}, () => (p.getStringList(swapLocksKey) ?? const []).toSet());
}

Future<void> saveSwapLocks(Set<String> codes) async {
  swapLocks.value = {...codes};
  await (await SharedPreferences.getInstance()).setStringList(swapLocksKey, codes.toList());
}
