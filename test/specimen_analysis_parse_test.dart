import 'package:flutter_test/flutter_test.dart';
import 'package:otzar_app/app/data/services/specimen_analysis_service.dart';
import 'package:otzar_app/app/data/services/tflite_classifier_service.dart';

void main() {
  test('cloud payload maps to a successful mineral result', () {
    final classifier = TfliteClassifierService();
    final result = SpecimenAnalysisService.resultFromCloudPayload(
      {
        'mineral_label': 'quartz',
        'confidence': 0.86,
        'alternatives': [
          {'label': 'chalcedony', 'confidence': 0.08},
        ],
        'description': 'Clear crystalline quartz specimen.',
        'identification_tips': 'Check hardness against glass.',
        'execution_mode': 'Gemini + Cloud Vision',
      },
      classifier,
    );

    expect(result.status, ClassificationStatus.success);
    expect(result.mineralName.toLowerCase(), contains('quartz'));
    expect(result.confidencePercentage, 86.0);
    expect(result.alternativeCandidates, isNotEmpty);
    expect(result.description, 'Clear crystalline quartz specimen.');
    expect(result.executionMode, 'Gemini + Cloud Vision');
  });

  test('online scans never choose the on-device model', () {
    expect(
      SpecimenAnalysisService.resolveRoute(online: true, isModelActive: true),
      AnalysisRoute.cloud,
    );
    expect(
      SpecimenAnalysisService.resolveRoute(online: true, isModelActive: false),
      AnalysisRoute.cloud,
    );
  });

  test('offline scans use TFLite only while the model is active', () {
    expect(
      SpecimenAnalysisService.resolveRoute(online: false, isModelActive: true),
      AnalysisRoute.tflite,
    );
    expect(
      SpecimenAnalysisService.resolveRoute(online: false, isModelActive: false),
      AnalysisRoute.unavailable,
    );
  });

  test('unknown cloud label is treated as low confidence', () {
    final classifier = TfliteClassifierService();
    final result = SpecimenAnalysisService.resultFromCloudPayload(
      {
        'mineral_label': 'unknown',
        'confidence': 0.91,
        'alternatives': [],
      },
      classifier,
    );

    expect(result.status, ClassificationStatus.lowConfidence);
  });
}
