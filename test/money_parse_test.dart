import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/currency.dart';

void main() {
  final usd = currencyByCode('USD');
  final pkr = currencyByCode('PKR');
  final jpy = currencyByCode('JPY');

  int? p(String s, [CurrencyOption? c]) => parseMoneyMinor(s, c ?? usd);

  group('two-decimal currency', () {
    test('whole and fractional', () {
      expect(p('100'), 10000);
      expect(p('100.50'), 10050);
      expect(p('100,50'), 10050);
      expect(p('100.5'), 10050);
      expect(p('0.05'), 5);
      expect(p('.5'), 50);
      expect(p('5.'), 500);
      expect(p('0'), 0);
      expect(p('007.10'), 710);
    });

    test('grouping spaces are stripped', () {
      expect(p('1 000'), 100000);
      expect(p(' 1 000,25 '), 100025);
    });

    test('never goes through double', () {
      // 0.29 * 100 == 28.999999999999996 as a double.
      expect(p('0.29'), 29);
      expect(p('1.15'), 115);
      expect(p('4503599627370.51'), 450359962737051);
    });

    test('rejects invalid input', () {
      for (final s in [
        '',
        ' ',
        '.',
        ',',
        'abc',
        '12a',
        '-5',
        '+5',
        '1.234',
        '1,2,3',
        '1.2.3',
        '1,234.50',
        '1e3',
        '1234567890123456',
      ]) {
        expect(p(s), isNull, reason: s);
      }
    });
  });

  group('zero-decimal currencies', () {
    test('minor units stay x100 to match formatMoney', () {
      expect(p('500', pkr), 50000);
      expect(p('500', jpy), 50000);
      expect(formatMoney(p('500', pkr)!, pkr), contains('500'));
    });

    test('fractions are rejected', () {
      expect(p('500.5', pkr), isNull);
      expect(p('500,50', jpy), isNull);
    });

    test('a bare trailing separator is still a whole number', () {
      expect(p('500.', pkr), 50000);
    });
  });
}
