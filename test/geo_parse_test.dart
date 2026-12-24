import 'package:flutter_test/flutter_test.dart';
import 'package:otzar_app/app/core/utils/geo_parse.dart';

void main() {
  test('parses decimal and hemisphere GPS strings', () {
    expect(parseCoordinate(-12.9783), -12.9783);
    expect(parseCoordinate('12.9783°S'), -12.9783);
    expect(parseCoordinate('028.6234°E'), 28.6234);
    expect(parseCoordinate('28.5 W'), -28.5);
    expect(parseCoordinate(''), isNull);
  });

  test('parses specimen estimate amounts', () {
    expect(parseEstimateAmount(r'$25 / kg'), 25);
    expect(parseEstimateAmount('Assay Required'), 0);
  });
}
