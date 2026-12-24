import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../data/services/storage_service.dart';
import 'app_pages.dart';

class AuthMiddleware extends GetMiddleware {
  @override
  RouteSettings? redirect(String? route) {
    if (!Get.isRegistered<StorageService>()) {
      return const RouteSettings(name: Routes.EMAIL_ACCESS);
    }

    final storage = Get.find<StorageService>();
    if (storage.isSessionUnlocked) return null;

    if (storage.currentUser != null || storage.isAuthenticated) {
      return const RouteSettings(
        name: Routes.PIN_ACCESS,
        arguments: {'unlock': true},
      );
    }

    return const RouteSettings(name: Routes.EMAIL_ACCESS);
  }
}
