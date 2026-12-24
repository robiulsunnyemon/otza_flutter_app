import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import '../constants/api_endpoints.dart';
import 'api_client.dart';
import 'storage_service.dart';
import 'tflite_classifier_service.dart';

enum AnalysisRoute { cloud, tflite, unavailable }

class SpecimenAnalysisService extends GetxService {
  final ApiClient _apiClient = Get.find<ApiClient>();
  final StorageService _storage = Get.find<StorageService>();
  final TfliteClassifierService _classifier = Get.find<TfliteClassifierService>();

  final lastExecutionMode = 'On-device TFLite'.obs;
  final isModelActive = true.obs;

  @override
  void onInit() {
    super.onInit();
    isModelActive.value = _storage.isModelActive;
  }

  Future<bool> get isOnline async {
    final results = await Connectivity().checkConnectivity();
    return results.any((result) => result != ConnectivityResult.none);
  }

  /// Online scans never use the on-device model.
  /// Offline scans use TFLite only while [isModelActive] is true.
  static AnalysisRoute resolveRoute({
    required bool online,
    required bool isModelActive,
  }) {
    if (online) return AnalysisRoute.cloud;
    if (isModelActive) return AnalysisRoute.tflite;
    return AnalysisRoute.unavailable;
  }

  Future<void> refreshModelStatus() async {
    try {
      final response = await _apiClient.get(ApiEndpoints.modelStatus);
      if (!response.isOk || response.body is! Map) return;
      final data = (response.body as Map)['data'];
      if (data is! Map || data['isModelActive'] == null) return;
      final active = data['isModelActive'] == true;
      isModelActive.value = active;
      await _storage.setIsModelActive(active);
    } catch (e) {
      if (kDebugMode) print('Model status refresh failed: $e');
    }
  }

  Future<MineralClassificationResult> analyzeCurrentSpecimen() async {
    final online = await isOnline;
    if (online) {
      await refreshModelStatus();
    }

    final route = resolveRoute(
      online: online,
      isModelActive: isModelActive.value,
    );

    if (route == AnalysisRoute.cloud) {
      final token = _storage.accessToken;
      if (token == null || token.isEmpty) {
        return _fail(
          'Sign in to analyze specimens online. The on-device model is not used while the phone is online.',
        );
      }
      final cloudResult = await _analyzeWithCloud();
      if (cloudResult != null) {
        lastExecutionMode.value = cloudResult.executionMode ??
            (isModelActive.value ? 'Gemini + Cloud Vision' : 'Cloud Vision');
        _classifier.activeResult.value = cloudResult;
        return cloudResult;
      }
      return _fail(
        isModelActive.value
            ? 'Online analysis failed. The on-device model is not used while the phone is online.'
            : 'Cloud Vision analysis failed. The on-device model is turned off.',
      );
    }

    if (route == AnalysisRoute.tflite) {
      final localResult = await _classifier.classifySpecimen();
      lastExecutionMode.value = localResult.executionMode ?? 'On-device TFLite';
      return localResult;
    }

    return _fail(
      'The on-device model is turned off. Connect to the internet to use Cloud Vision.',
    );
  }

  MineralClassificationResult _fail(String message) {
    final errorResult = MineralClassificationResult.error(
      status: ClassificationStatus.inferenceFailed,
      errorMessage: message,
    );
    lastExecutionMode.value = errorResult.executionMode ?? 'Execution Error';
    _classifier.activeResult.value = errorResult;
    return errorResult;
  }

  Future<MineralClassificationResult?> _analyzeWithCloud() async {
    final photoPath = _classifier.capturedPhotoPath.value;
    if (photoPath == null || photoPath.isEmpty) return null;

    final file = File(photoPath);
    if (!file.existsSync()) return null;

    final previousTimeout = _apiClient.timeout;
    try {
      _apiClient.timeout = const Duration(seconds: 45);
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;

      final form = FormData({
        'file': MultipartFile(
          bytes,
          filename: 'specimen.jpg',
          contentType: 'image/jpeg',
        ),
      });
      final response = await _apiClient.post(ApiEndpoints.analyzeSpecimen, form);
      if (!response.isOk || response.body is! Map) {
        if (kDebugMode) {
          print('Cloud specimen analysis unavailable: ${response.statusCode}');
        }
        return null;
      }

      final body = Map<String, dynamic>.from(response.body as Map);
      final data = body['data'];
      if (data is! Map) return null;
      return resultFromCloudPayload(Map<String, dynamic>.from(data), _classifier);
    } catch (e) {
      if (kDebugMode) print('Cloud specimen analysis failed: $e');
      return null;
    } finally {
      _apiClient.timeout = previousTimeout;
    }
  }

  static MineralClassificationResult resultFromCloudPayload(
    Map<String, dynamic> data,
    TfliteClassifierService classifier,
  ) {
    final label = (data['mineral_label'] ?? 'unknown').toString();
    final confidence = ((data['confidence'] as num?)?.toDouble() ?? 0) * 100;
    final clamped = confidence.clamp(0.1, 99.9);
    final specimen = classifier.getSpecimenByLabel(label);
    final colors = ['#00E5FF', '#00C853', '#D4AF37', '#FF9800'];
    final alternatives = <Map<String, dynamic>>[];
    final rawAlternatives = data['alternatives'];
    if (rawAlternatives is List) {
      for (var i = 0; i < rawAlternatives.length && alternatives.length < 4; i++) {
        final item = rawAlternatives[i];
        if (item is! Map) continue;
        final altLabel = (item['label'] ?? '').toString();
        if (altLabel.isEmpty) continue;
        final altSpecimen = classifier.getSpecimenByLabel(altLabel);
        final altPct = (((item['confidence'] as num?)?.toDouble() ?? 0) * 100).round();
        alternatives.add({
          'name': altSpecimen.name,
          'pct': altPct,
          'color': colors[alternatives.length % colors.length],
        });
      }
    }

    final unknown = label.trim().isEmpty || label.toLowerCase() == 'unknown';
    final status = (unknown || clamped < 70.0)
        ? ClassificationStatus.lowConfidence
        : ClassificationStatus.success;

    return MineralClassificationResult(
      specimen: specimen,
      confidencePercentage: double.parse(clamped.toStringAsFixed(1)),
      alternativeCandidates: alternatives,
      status: status,
      executionMode: (data['execution_mode'] ?? 'Gemini + Cloud Vision').toString(),
      descriptionOverride: data['description']?.toString(),
      identificationTipsOverride: data['identification_tips']?.toString(),
    );
  }
}
