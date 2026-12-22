import 'package:flutter/material.dart';

import 'shopping.dart';

/// "×2", or the weight.
String amountText(int qty, double? kg, {bool weighted = false}) =>
    kg != null || weighted ? kgText(kg ?? qty.toDouble()) : '\u2066×$qty\u2069';

/// "כבר ברשימה", with how much of it there is now.
String alreadyOnListText(Grown grown, {bool weighted = false}) =>
    'כבר ברשימה, עכשיו ${amountText(grown.qty, grown.kg, weighted: weighted)}';

/// Says that what was just added was already on the list, how much of it there is now, and offers to take it back.
/// False when it was a new row ([grown] is null): the screen says what it always does.
bool sayAlreadyOnList(ScaffoldMessengerState messenger, Grown? grown, {bool weighted = false}) {
  if (grown == null) return false;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      persist: false,
      content: Text(alreadyOnListText(grown, weighted: weighted)),
      action: SnackBarAction(label: 'בטל', onPressed: () => ShoppingList.instance.undoAdd(grown)),
    ));
  return true;
}
