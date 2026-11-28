import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/shared/widgets/amount_keypad.dart';

String _press(String keys) => keys
    .split('')
    .fold('', (value, key) => applyAmountKey(value, key));

void main() {
  test('builds amounts and ignores presses that would make them invalid', () {
    expect(_press('1250'), '1250');
    expect(_press('007'), '7');
    expect(_press('.5'), '0.5');
    expect(_press('1.2.34'), '1.23');
    expect(_press('1234567890'), '123456789');
    expect(applyAmountKey('12', kAmountBackspace), '1');
    expect(applyAmountKey('', kAmountBackspace), '');
  });

  test('formats thousands and keeps the typed decimals', () {
    expect(formatAmountInput(''), '0');
    expect(formatAmountInput('50000'), '50,000');
    expect(formatAmountInput('1250.'), '1,250.');
    expect(formatAmountInput('1250.50'), '1,250.50');
  });
}
