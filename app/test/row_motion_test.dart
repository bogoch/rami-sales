import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/screens/row_motion.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/ui.dart';

ListItem _item(String id, {bool done = false, int ts = 1}) => ListItem(id: id, name: id, done: done, ts: ts);

void main() {
  testWidgets('a ticked row holds, folds, then shows in the cart; several go together', (t) async {
    final m = RowMotion(() {});
    final a = _item('a'), b = _item('b', ts: 2);
    m.sync([a, b], animate: true);
    expect(m.entering('a'), isFalse); // the list as it was on opening

    m.tick(a);
    a
      ..done = true
      ..ts = 9;
    m.sync([a, b], animate: true);
    expect(m.shownDone(a), isFalse);
    expect(m.shownTs(a), 1); // keeps its place
    await t.pump(const Duration(milliseconds: 200));
    m.tick(b); // a second tick: the first one waits for it
    b.done = true;
    await t.pump(const Duration(milliseconds: 200));
    expect(m.folding('a'), isFalse);
    await t.pump(const Duration(milliseconds: 60));
    expect(m.folding('a') && m.folding('b'), isTrue);
    await t.pump(FoldRow.time);
    expect(m.shownDone(a) && m.shownDone(b), isTrue);
    expect(m.entering('a'), isTrue);
    expect(m.highlight('a'), isFalse);
    m.dispose();
  });

  testWidgets('taken back before it moved: it stays where it was', (t) async {
    final m = RowMotion(() {});
    final a = _item('a');
    m.sync([a], animate: true);
    m.tick(a);
    a
      ..done = true
      ..ts = 5;
    await t.pump(const Duration(milliseconds: 100));
    m.tick(a);
    a
      ..done = false
      ..ts = 6;
    m.sync([a], animate: true);
    await t.pump(const Duration(seconds: 1));
    expect(m.shownDone(a), isFalse);
    expect(m.shownTs(a), 1);
    m.dispose();
  });

  testWidgets('new rows and the partner\'s ticks unfold at once; reduced motion does nothing', (t) async {
    final m = RowMotion(() {});
    final a = _item('a');
    m.sync([a], animate: true);
    final b = _item('b');
    m.sync([a, b], animate: true);
    expect(m.highlight('b'), isTrue);
    a.done = true; // from the other phone
    m.sync([a, b], animate: true);
    expect(m.shownDone(a), isTrue);
    expect(m.entering('a'), isTrue);
    await t.pump(const Duration(seconds: 1));
    expect(m.entering('a') || m.entering('b'), isFalse);

    final c = _item('c');
    m.sync([a, b, c], animate: false);
    expect(m.entering('c'), isFalse);
    m.dispose();
  });

  testWidgets('nothing moves while a finger is down', (t) async {
    Fingers.watch();
    addTearDown(Fingers.unwatch);
    final m = RowMotion(() {});
    final a = _item('a');
    m.sync([a], animate: true);
    final finger = await t.startGesture(Offset.zero);
    m.tick(a);
    await t.pump(const Duration(seconds: 1));
    expect(m.folding('a'), isFalse);
    await finger.up();
    await t.pump(const Duration(milliseconds: 150));
    expect(m.folding('a'), isTrue);
    await t.pump(const Duration(seconds: 1));
    m.dispose();
  });
}
