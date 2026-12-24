import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/values/app_strings.dart';
import '../constants/api_endpoints.dart';
import 'api_client.dart';
import 'storage_service.dart';
import 'tflite_classifier_service.dart';

class NeuralModelSyncService extends GetxService {
  final ApiClient _apiClient = Get.find<ApiClient>();
  final StorageService _storage = Get.find<StorageService>();

  final isCheckingForUpdate = false.obs;
  final isDownloading = false.obs;
  final downloadProgress = 0.0.obs;
  final activeModelVersion = 'v4.2.1'.obs;
  final latestReleaseNotes = ''.obs;

  @override
  void onInit() {
    super.onInit();
    activeModelVersion.value = _storage.activeNeuralVersion;
  }

  Future<Directory> getNeuralModelsDirectory() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final modelsDir = Directory('${docsDir.path}/neural_models');
    if (!modelsDir.existsSync()) {
      modelsDir.createSync(recursive: true);
    }
    return modelsDir;
  }

  bool _isAllowedDownloadUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) return false;
    final allowedHost = Uri.parse(ApiEndpoints.baseUrl).host;
    return uri.host == allowedHost;
  }

  Future<bool> _downloadTextFile(String url, String path) async {
    if (!_isAllowedDownloadUrl(url)) return false;
    final response = await _apiClient.get(url);
    if (response.isOk && response.bodyString != null) {
      await File(path).writeAsString(response.bodyString!);
      return true;
    }
    return false;
  }

  Future<bool> _downloadBinaryFile(String url, String path) async {
    if (!_isAllowedDownloadUrl(url)) return false;
    final response = await _apiClient.get(url);
    final stream = response.bodyBytes;
    if (!response.isOk || stream == null) return false;
    final bytes = await stream.fold<List<int>>(<int>[], (prev, chunk) => prev..addAll(chunk));
    if (bytes.isEmpty) return false;
    await File(path).writeAsBytes(bytes, flush: true);
    return true;
  }

  Future<bool> checkAndSyncModel({bool isUserInitiated = false}) async {
    if (isCheckingForUpdate.value || isDownloading.value) return false;

    try {
      isCheckingForUpdate.value = true;

      var response = await _apiClient.get(ApiEndpoints.neuralModelLatest);
      if (!response.isOk) {
        _apiClient.baseUrl = ApiEndpoints.fallbackLocalUrl;
        response = await _apiClient.get(ApiEndpoints.neuralModelLatest);
      }

      if (!response.isOk || response.body == null || response.body['data'] == null) {
        if (isUserInitiated) {
          Get.snackbar(
            AppStrings.snackNeuralEngineTitle,
            AppStrings.snackNeuralEngineRunningMsg(activeModelVersion.value),
            snackPosition: SnackPosition.BOTTOM,
            duration: const Duration(seconds: 3),
          );
        }
        return false;
      }

      final Map<String, dynamic> data = Map<String, dynamic>.from(response.body['data']);
      if (data['isModelActive'] != null) {
        await _storage.setIsModelActive(data['isModelActive'] == true);
      }
      final cloudVersion = data['version']?.toString() ?? activeModelVersion.value;
      latestReleaseNotes.value = data['release_notes']?.toString() ?? '';

      if (cloudVersion == _storage.activeNeuralVersion) {
        if (isUserInitiated) {
          Get.snackbar(
            AppStrings.snackNeuralModelUpToDateTitle,
            AppStrings.snackNeuralModelUpToDateMsg(localVersionLabel()),
            snackPosition: SnackPosition.BOTTOM,
            duration: const Duration(seconds: 3),
          );
        }
        return false;
      }

      isDownloading.value = true;
      downloadProgress.value = 0.15;
      final modelsDir = await getNeuralModelsDirectory();

      final labelsUrl = data['labels_url']?.toString();
      final dbUrl = data['minerals_db_url']?.toString();
      final modelUrl = data['model_url']?.toString() ?? data['tflite_url']?.toString();

      var labelsOk = labelsUrl == null;
      var dbOk = dbUrl == null;
      var modelOk = modelUrl == null;

      if (labelsUrl != null) {
        labelsOk = await _downloadTextFile(labelsUrl, '${modelsDir.path}/labels.txt');
      }
      downloadProgress.value = 0.4;

      if (dbUrl != null) {
        dbOk = await _downloadTextFile(dbUrl, '${modelsDir.path}/minerals_db.json');
      }
      downloadProgress.value = 0.7;

      if (modelUrl != null) {
        modelOk = await _downloadBinaryFile(
          modelUrl,
          '${modelsDir.path}/dinov2_minerals.tflite',
        );
      }
      downloadProgress.value = 1.0;

      if (!labelsOk && !dbOk && !modelOk) {
        if (isUserInitiated) {
          Get.snackbar(
            AppStrings.snackNeuralEngineTitle,
            'Model update files could not be downloaded from the approved host.',
            snackPosition: SnackPosition.BOTTOM,
          );
        }
        return false;
      }

      await _storage.setActiveNeuralVersion(cloudVersion);
      await _storage.setLastModelSyncDate(DateTime.now().toIso8601String());
      activeModelVersion.value = cloudVersion;

      if (Get.isRegistered<TfliteClassifierService>()) {
        await Get.find<TfliteClassifierService>().reloadModel();
      }

      if (isUserInitiated) {
        Get.snackbar(
          AppStrings.snackNeuralModelUpgradedTitle,
          AppStrings.snackNeuralModelUpgradedMsg(cloudVersion),
          snackPosition: SnackPosition.BOTTOM,
          duration: const Duration(seconds: 4),
        );
      }
      return true;
    } catch (e) {
      if (kDebugMode) print('Neural Model OTA sync failed: $e');
      return false;
    } finally {
      isCheckingForUpdate.value = false;
      isDownloading.value = false;
    }
  }

  String localVersionLabel() => _storage.activeNeuralVersion;
}
