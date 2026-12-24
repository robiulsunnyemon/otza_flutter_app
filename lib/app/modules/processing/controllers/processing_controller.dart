import 'dart:async';
import 'package:get/get.dart';
import '../../../data/services/specimen_analysis_service.dart';
import '../../../routes/app_pages.dart';

class ProcessingController extends GetxController {
  final progress = 0.obs;
  final consoleLines = <String>[].obs;
  final analysisModeLabel = 'CHECKING CONNECTION · TFLITE READY'.obs;
  final SpecimenAnalysisService _analysis = Get.find<SpecimenAnalysisService>();

  static const List<String> offlineStream = [
    'Initializing on-device TFLite mineral classifier...',
    'Preparing image tensor for the local model...',
    'Matching the specimen against 112 mineral classes...',
    'Computing confidence scores and top alternatives...',
    'Looking up the local minerals database...',
    'Offline geological classification complete.',
  ];

  static const List<String> onlineStream = [
    'Network available. Sending specimen photo to OTZAR backend...',
    'Running Cloud Vision labels and OCR on the server...',
    'Asking Gemini to identify the mineral from the photo...',
    'Matching the result against the 112-label field list...',
    'Loading local mineral properties for the identified class...',
    'Online Gemini + Cloud Vision analysis complete.',
  ];

  static const List<String> cloudVisionStream = [
    'Network available. Sending specimen photo to OTZAR backend...',
    'On-device model is off. Using Cloud Vision only...',
    'Reading Cloud Vision labels for the specimen...',
    'Matching Vision labels against the 112-label field list...',
    'Loading local mineral properties for the identified class...',
    'Online Cloud Vision analysis complete.',
  ];

  Timer? _streamTimer;

  @override
  void onInit() {
    super.onInit();
    _startInferencePipeline();
  }

  Future<void> _startInferencePipeline() async {
    final online = await _analysis.isOnline;
    if (online) {
      await _analysis.refreshModelStatus();
    }
    final modelActive = _analysis.isModelActive.value;
    analysisModeLabel.value = online
        ? (modelActive
            ? 'ONLINE GEMINI + CLOUD VISION · MODEL OFFLINE ONLY'
            : 'ONLINE CLOUD VISION · ON-DEVICE MODEL OFF')
        : (modelActive
            ? 'ON-DEVICE TFLITE INFERENCE · OFFLINE MODE'
            : 'ON-DEVICE MODEL OFF · CLOUD VISION REQUIRED');
    final stream = online
        ? (modelActive ? onlineStream : cloudVisionStream)
        : offlineStream;

    int index = 0;
    _streamTimer = Timer.periodic(const Duration(milliseconds: 240), (timer) async {
      if (index < stream.length) {
        consoleLines.add(stream[index]);
        progress.value = (((index + 1) / stream.length) * 100).round();
        index++;
      } else {
        timer.cancel();
        await _analysis.analyzeCurrentSpecimen();
        analysisModeLabel.value = _analysis.lastExecutionMode.value;
        Timer(const Duration(milliseconds: 300), () {
          Get.offNamed(Routes.RESULT);
        });
      }
    });
  }

  @override
  void onClose() {
    _streamTimer?.cancel();
    super.onClose();
  }
}
