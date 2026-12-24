import 'shopping.dart';

/// "אני בדרך לסופר, חסר משהו?" for WhatsApp, with what is on the list already in one short paragraph, so nobody
/// asks for it again.
String onTheWayText(List<ListItem> open, {int max = 12}) {
  const ask = 'אני בדרך לסופר, חסר משהו?';
  if (open.isEmpty) return ask;
  final names = [
    for (final i in open.take(max)) '${i.title}${i.kg != null ? ' ${kgText(i.kg!)}' : i.qty > 1 ? ' ×${i.qty}' : ''}',
  ];
  final more = open.length - names.length;
  return '$ask\n\nכבר ברשימה: ${names.join(', ')}${more > 0 ? ' ועוד $more' : ''}';
}
