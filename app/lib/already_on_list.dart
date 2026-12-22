import 'package:flutter/material.dart';

import 'shopping.dart';

/// Says that what was just added was already on the list, how much of it there is now, and offers to take it back.
/// False when it was a new row ([grown] is null): the screen says what it always does.
bool sayAlreadyOnList(ScaffoldMessengerState messenger, Grown? grown, {bool weighted = false}) {
  if (grown == null) return false;
  final now = grown.kg != null || weighted ? kgText(grown.kg ?? grown.qty.toDouble()) : '\u2066×${grown.qty}\u2069';
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      persist: false,
      content: Text('כבר ברשימה, עכשיו $now'),
      action: SnackBarAction(label: 'בטל', onPressed: () => ShoppingList.instance.undoAdd(grown)),
    ));
  return true;
}
