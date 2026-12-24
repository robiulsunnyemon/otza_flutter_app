import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:otzar_app/app/core/utils/specimen_crop.dart';

void main() {
  test('crops a specimen sitting on a large black background', () {
    final image = img.Image(width: 200, height: 200);
    img.fill(image, color: img.ColorRgb8(0, 0, 0));
    img.fillRect(
      image,
      x1: 70,
      y1: 60,
      x2: 130,
      y2: 140,
      color: img.ColorRgb8(210, 170, 40),
    );

    final cropped = cropSpecimenFromDarkBackground(image);

    expect(cropped.width, lessThan(image.width));
    expect(cropped.height, lessThan(image.height));
    expect(cropped.width, greaterThan(60));
    expect(cropped.height, greaterThan(80));
  });

  test('leaves a filled field photo unchanged', () {
    final image = img.Image(width: 120, height: 120);
    img.fill(image, color: img.ColorRgb8(90, 80, 70));

    final cropped = cropSpecimenFromDarkBackground(image);

    expect(cropped.width, image.width);
    expect(cropped.height, image.height);
  });
}
