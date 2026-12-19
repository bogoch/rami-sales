import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/backup.dart';
import 'package:rami_sales/club_card.dart';

List<int> w(String s) => [for (final c in s.codeUnits) c - 48];

void main() {
  test('every symbol is 11 modules (stop 13) with an even number of bar modules', () {
    expect(code128Patterns.length, 107);
    for (var v = 0; v < code128Patterns.length; v++) {
      final ws = w(code128Patterns[v]);
      expect(ws.fold<int>(0, (a, b) => a + b), v == 106 ? 13 : 11, reason: 'symbol $v');
      var bars = 0;
      for (var i = 0; i < ws.length; i += 2) {
        bars += ws[i];
      }
      expect(bars.isEven, isTrue, reason: 'symbol $v');
    }
    expect(code128Patterns.toSet().length, 107, reason: 'no duplicate patterns');
  });

  test('"AB": Start B, A=33, B=34, checksum (104+33+68)%103=102, Stop', () {
    expect(code128BValues('AB'), [104, 33, 34, 102, 106]);
    expect(code128BWidths('AB'), [
      ...w('211214'), // Start B
      ...w('111323'), // A
      ...w('131123'), // B
      ...w('411131'), // 102
      ...w('2331112'), // Stop
    ]);
  });

  test('digits: "1234" checksum (104 + 17 + 18*2 + 19*3 + 20*4) % 103 = 88', () {
    // '1'..'4' are values 17..20 in set B
    expect(code128BValues('1234'), [104, 17, 18, 19, 20, 88, 106]);
    expect(code128BWidths('1234'), [
      ...w('211214'),
      ...w('123221'), // 17
      ...w('223211'), // 18
      ...w('221132'), // 19
      ...w('221231'), // 20
      ...w('421211'), // 88
      ...w('2331112'),
    ]);
    // 11 per symbol for start + 4 data + checksum, 13 for stop
    expect(code128BWidths('1234').fold<int>(0, (a, b) => a + b), 6 * 11 + 13);
  });

  test('checksum wraps mod 103', () {
    // "~~" = 94, 94: 104 + 94 + 188 = 386 = 3*103 + 77
    expect(code128BValues('~~'), [104, 94, 94, 77, 106]);
  });

  test('non-ASCII is refused', () {
    expect(() => code128BValues('א'), throwsArgumentError);
  });

  test('groups digits for reading', () {
    expect(groupDigits('0501234567'), '050 123 4567');
    expect(groupDigits('123456789'), '123 456 789');
    expect(groupDigits('1234567'), '123 4567');
    expect(groupDigits('12345678'), '123 456 78');
    expect(groupDigits('1234'), '1234');
    expect(groupDigits('12'), '12');
    expect(groupDigits(''), '');
  });

  test('club number is backed up, and a non-digit value rejects the backup', () {
    final v = decodeBackup(encodeBackup({'clubNumber': '0501234567'}, DateTime(2026, 12, 19)));
    expect(v['clubNumber'], '0501234567');
    expect(
        () => decodeBackup('{"app":"rami-sales-backup","v":1,"prefs":{"clubNumber":{"t":"s","v":"12ab"}}}'),
        throwsFormatException);
  });
}
