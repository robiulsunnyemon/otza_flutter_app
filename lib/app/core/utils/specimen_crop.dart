import 'package:image/image.dart' as img;

/// Crops a studio-style dark background so the specimen fills more of the
/// 224x224 classifier frame. Leaves field photos unchanged when the subject
/// already occupies most of the image.
img.Image cropSpecimenFromDarkBackground(
  img.Image image, {
  int lumaThreshold = 22,
  double maxFillRatio = 0.88,
  double minForegroundRatio = 0.02,
  double paddingRatio = 0.06,
}) {
  if (image.width < 8 || image.height < 8) return image;

  var minX = image.width;
  var minY = image.height;
  var maxX = 0;
  var maxY = 0;
  var foreground = 0;

  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final pixel = image.getPixel(x, y);
      final luma = (0.2126 * pixel.r) + (0.7152 * pixel.g) + (0.0722 * pixel.b);
      if (luma <= lumaThreshold) continue;
      foreground++;
      if (x < minX) minX = x;
      if (y < minY) minY = y;
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
    }
  }

  final totalPixels = image.width * image.height;
  if (foreground < totalPixels * minForegroundRatio) return image;
  if (maxX <= minX || maxY <= minY) return image;

  final boxWidth = maxX - minX + 1;
  final boxHeight = maxY - minY + 1;
  final fillRatio = (boxWidth * boxHeight) / totalPixels;
  if (fillRatio >= maxFillRatio) return image;

  final pad = (paddingRatio * (boxWidth > boxHeight ? boxWidth : boxHeight)).round();
  final left = (minX - pad).clamp(0, image.width - 1);
  final top = (minY - pad).clamp(0, image.height - 1);
  final right = (maxX + pad).clamp(0, image.width - 1);
  final bottom = (maxY + pad).clamp(0, image.height - 1);
  final cropWidth = right - left + 1;
  final cropHeight = bottom - top + 1;
  if (cropWidth < 8 || cropHeight < 8) return image;

  return img.copyCrop(
    image,
    x: left,
    y: top,
    width: cropWidth,
    height: cropHeight,
  );
}
