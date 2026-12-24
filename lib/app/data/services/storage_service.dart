import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import '../models/user_model.dart';

class StorageService extends GetxService {
  late final GetStorage _box;
  final FlutterSecureStorage _secure = const FlutterSecureStorage();

  static const String _keyAccessToken = 'access_token';
  static const String _keyRefreshToken = 'refresh_token';
  static const String _keyUser = 'current_user';
  static const String _keyLastEmail = 'last_email';
  static const String _keyLocalAvatarPath = 'local_avatar_path';
  static const String _keyAvatarPendingSync = 'avatar_pending_sync';
  static const String _keyPendingAvatarPath = 'pending_avatar_path';
  static const String _keyCellularSync = 'cellular_sync_enabled';
  static const String _keyDiscoveryLogs = 'discovery_logs';
  static const String _keyDiscoveryLogsEnc = 'discovery_logs_enc';
  static const String _keyActiveNeuralVersion = 'active_neural_version';
  static const String _keyIsModelActive = 'is_model_active';
  static const String _keyLastModelSyncDate = 'last_model_sync_date';
  static const String _keyFaceIdEnabled = 'face_id_enabled';
  static const String _keyBiometricToken = 'biometric_session_token';
  static const String _keyProfilePendingSync = 'profile_pending_sync';
  static const String _keyVaultKey = 'vault_aes_key';
  static const String _keyPinSalt = 'pin_salt';
  static const String _keyPinHash = 'pin_hash';
  static const String _keyDeviceId = 'device_id';
  static const String _keySessionUnlocked = 'session_unlocked';

  String? _accessToken;
  String? _refreshToken;
  String? _biometricToken;
  String? _userJson;
  String? _pinSalt;
  String? _pinHash;
  String? _deviceId;
  String? _vaultKeyB64;
  bool _sessionUnlocked = false;
  List<Map<String, dynamic>> _logs = [];
  bool _secureAvailable = true;

  Future<StorageService> init() async {
    await GetStorage.init();
    _box = GetStorage();
    await _loadSecureCache();
    await _migrateLegacySecrets();
    await _ensureVaultKey();
    await _ensureDeviceId();
    await _loadDiscoveryLogs();
    return this;
  }

  Future<void> _loadSecureCache() async {
    _accessToken = await _readSecure(_keyAccessToken);
    _refreshToken = await _readSecure(_keyRefreshToken);
    _biometricToken = await _readSecure(_keyBiometricToken);
    _userJson = await _readSecure(_keyUser);
    _pinSalt = await _readSecure(_keyPinSalt);
    _pinHash = await _readSecure(_keyPinHash);
    _deviceId = await _readSecure(_keyDeviceId);
    _vaultKeyB64 = await _readSecure(_keyVaultKey);
    _sessionUnlocked = (await _readSecure(_keySessionUnlocked)) == '1';
  }

  Future<void> _migrateLegacySecrets() async {
    await _migrateSecret(_keyAccessToken, (v) => _accessToken = v);
    await _migrateSecret(_keyRefreshToken, (v) => _refreshToken = v);
    await _migrateSecret(_keyBiometricToken, (v) => _biometricToken = v);
    await _migrateSecret(_keyUser, (v) => _userJson = v);

    if (_box.hasData(_keyDiscoveryLogs) && _logs.isEmpty) {
      final raw = _box.read<List<dynamic>>(_keyDiscoveryLogs);
      if (raw != null) {
        _logs = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        await _persistDiscoveryLogs();
        await _box.remove(_keyDiscoveryLogs);
      }
    }
  }

  Future<void> _migrateSecret(String key, void Function(String value) assign) async {
    final legacy = _box.read<String>(key);
    if (legacy == null || legacy.isEmpty) return;
    assign(legacy);
    await _writeSecure(key, legacy);
    await _box.remove(key);
  }

  Future<void> _ensureVaultKey() async {
    if (_vaultKeyB64 != null && _vaultKeyB64!.isNotEmpty) return;
    final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    _vaultKeyB64 = base64Encode(bytes);
    await _writeSecure(_keyVaultKey, _vaultKeyB64!);
  }

  Future<void> _ensureDeviceId() async {
    if (_deviceId != null && _deviceId!.isNotEmpty) return;
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    _deviceId = 'otzar-${base64UrlEncode(bytes).replaceAll('=', '')}';
    await _writeSecure(_keyDeviceId, _deviceId!);
  }

  Future<String?> _readSecure(String key) async {
    if (!_secureAvailable) return _box.read<String>('secure_$key');
    try {
      return await _secure.read(key: key);
    } catch (e) {
      _secureAvailable = false;
      if (kDebugMode) print('Secure storage unavailable, using fallback: $e');
      return _box.read<String>('secure_$key');
    }
  }

  Future<void> _writeSecure(String key, String value) async {
    if (!_secureAvailable) {
      await _box.write('secure_$key', value);
      return;
    }
    try {
      await _secure.write(key: key, value: value);
    } catch (e) {
      _secureAvailable = false;
      if (kDebugMode) print('Secure storage write fallback: $e');
      await _box.write('secure_$key', value);
    }
  }

  Future<void> _deleteSecure(String key) async {
    if (!_secureAvailable) {
      await _box.remove('secure_$key');
      return;
    }
    try {
      await _secure.delete(key: key);
    } catch (_) {
      await _box.remove('secure_$key');
    }
  }

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  String? get lastEmail => _box.read<String>(_keyLastEmail);
  String get deviceId => _deviceId ?? 'otzar-unknown';
  bool get isAuthenticated => accessToken != null && accessToken!.isNotEmpty;
  bool get isSessionUnlocked => _sessionUnlocked && isAuthenticated;
  bool get hasLocalPin => _pinHash != null && _pinHash!.isNotEmpty;

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    _biometricToken = refreshToken;
    await _writeSecure(_keyAccessToken, accessToken);
    await _writeSecure(_keyRefreshToken, refreshToken);
    await _writeSecure(_keyBiometricToken, refreshToken);
  }

  Future<void> saveLastEmail(String email) async {
    await _box.write(_keyLastEmail, email);
  }

  Future<void> markSessionUnlocked() async {
    _sessionUnlocked = true;
    await _writeSecure(_keySessionUnlocked, '1');
  }

  Future<void> lockSession() async {
    _sessionUnlocked = false;
    await _deleteSecure(_keySessionUnlocked);
  }

  Future<void> savePinVerifier(String pin) async {
    final saltBytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    _pinSalt = base64Encode(saltBytes);
    _pinHash = _hashPin(pin, _pinSalt!);
    await _writeSecure(_keyPinSalt, _pinSalt!);
    await _writeSecure(_keyPinHash, _pinHash!);
  }

  bool verifyLocalPin(String pin) {
    if (_pinSalt == null || _pinHash == null) return false;
    return _hashPin(pin, _pinSalt!) == _pinHash;
  }

  String _hashPin(String pin, String salt) {
    return sha256.convert(utf8.encode('$salt::$pin')).toString();
  }

  UserModel? get currentUser {
    if (_userJson == null) return null;
    try {
      return UserModel.fromJson(jsonDecode(_userJson!) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveUser(UserModel user) async {
    _userJson = jsonEncode(user.toJson());
    await _writeSecure(_keyUser, _userJson!);
  }

  String? get localAvatarPath => _box.read<String>(_keyLocalAvatarPath);

  Future<void> saveLocalAvatarPath(String? path) async {
    if (path == null || path.isEmpty) {
      await _box.remove(_keyLocalAvatarPath);
    } else {
      await _box.write(_keyLocalAvatarPath, path);
    }
  }

  bool get isAvatarPendingSync => _box.read<bool>(_keyAvatarPendingSync) ?? false;
  String? get pendingAvatarPath => _box.read<String>(_keyPendingAvatarPath);

  Future<void> setAvatarPendingSync(bool pending, {String? path}) async {
    await _box.write(_keyAvatarPendingSync, pending);
    if (path != null && pending) {
      await _box.write(_keyPendingAvatarPath, path);
    } else if (!pending) {
      await _box.remove(_keyPendingAvatarPath);
    }
  }

  Future<void> clearPendingAvatarSync() async {
    await _box.remove(_keyAvatarPendingSync);
    await _box.remove(_keyPendingAvatarPath);
  }

  bool get isProfilePendingSync => _box.read<bool>(_keyProfilePendingSync) ?? false;

  Future<void> setProfilePendingSync(bool pending) async {
    await _box.write(_keyProfilePendingSync, pending);
  }

  bool get isCellularSyncEnabled => _box.read<bool>(_keyCellularSync) ?? true;

  Future<void> setCellularSyncEnabled(bool enabled) async {
    await _box.write(_keyCellularSync, enabled);
  }

  List<Map<String, dynamic>> getDiscoveryLogs() {
    return _logs.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> saveDiscoveryLog(Map<String, dynamic> log) async {
    _logs.insert(0, Map<String, dynamic>.from(log));
    await _persistDiscoveryLogs();
  }

  Future<void> markLogsAsSynced(List<String> tags) async {
    for (final l in _logs) {
      if (tags.contains(l['tag'])) {
        l['synced'] = true;
      }
    }
    await _persistDiscoveryLogs();
  }

  Future<void> updateDiscoveryLogPhotos(String tag, List<String> photos) async {
    for (final l in _logs) {
      if (l['tag'] == tag) {
        l['photos'] = photos;
        l['synced'] = true;
      }
    }
    await _persistDiscoveryLogs();
  }

  Future<void> markAllLogsAsSynced() async {
    for (final l in _logs) {
      l['synced'] = true;
    }
    await _persistDiscoveryLogs();
  }

  Future<void> _loadDiscoveryLogs() async {
    final encrypted = _box.read<String>(_keyDiscoveryLogsEnc);
    if (encrypted == null || encrypted.isEmpty) {
      _logs = [];
      return;
    }
    try {
      final decoded = _decrypt(encrypted);
      final raw = jsonDecode(decoded) as List<dynamic>;
      _logs = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      if (kDebugMode) print('Failed to decrypt discovery logs: $e');
      _logs = [];
    }
  }

  Future<void> _persistDiscoveryLogs() async {
    final payload = jsonEncode(_logs);
    await _box.write(_keyDiscoveryLogsEnc, _encrypt(payload));
  }

  String _encrypt(String plain) {
    final key = enc.Key(Uint8List.fromList(base64Decode(_vaultKeyB64!)));
    final iv = enc.IV.fromSecureRandom(16);
    final aes = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
    final encrypted = aes.encrypt(plain, iv: iv);
    return '${iv.base64}:${encrypted.base64}';
  }

  String _decrypt(String payload) {
    final parts = payload.split(':');
    if (parts.length != 2) {
      throw const FormatException('Invalid vault payload');
    }
    final key = enc.Key(Uint8List.fromList(base64Decode(_vaultKeyB64!)));
    final iv = enc.IV.fromBase64(parts[0]);
    final aes = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
    return aes.decrypt(enc.Encrypted.fromBase64(parts[1]), iv: iv);
  }

  String get activeNeuralVersion => _box.read<String>(_keyActiveNeuralVersion) ?? 'v4.2.1';
  Future<void> setActiveNeuralVersion(String version) async {
    await _box.write(_keyActiveNeuralVersion, version);
  }

  bool get isModelActive => _box.read<bool>(_keyIsModelActive) ?? true;
  Future<void> setIsModelActive(bool isActive) async {
    await _box.write(_keyIsModelActive, isActive);
  }

  String get lastModelSyncDate => _box.read<String>(_keyLastModelSyncDate) ?? '26 Aug 2026';
  Future<void> setLastModelSyncDate(String date) async {
    await _box.write(_keyLastModelSyncDate, date);
  }

  bool get isFaceIdEnabled => _box.read<bool>(_keyFaceIdEnabled) ?? false;
  Future<void> setFaceIdEnabled(bool enabled) async {
    await _box.write(_keyFaceIdEnabled, enabled);
  }

  String? get savedBiometricToken => _biometricToken ?? refreshToken;
  Future<void> saveBiometricToken(String token) async {
    _biometricToken = token;
    await _writeSecure(_keyBiometricToken, token);
  }

  Future<void> clearSession() async {
    _accessToken = null;
    _refreshToken = null;
    _biometricToken = null;
    _userJson = null;
    _pinSalt = null;
    _pinHash = null;
    _sessionUnlocked = false;
    await _deleteSecure(_keyAccessToken);
    await _deleteSecure(_keyRefreshToken);
    await _deleteSecure(_keyBiometricToken);
    await _deleteSecure(_keyUser);
    await _deleteSecure(_keyPinSalt);
    await _deleteSecure(_keyPinHash);
    await _deleteSecure(_keySessionUnlocked);
    await _box.remove(_keyLocalAvatarPath);
    await _box.remove(_keyAvatarPendingSync);
    await _box.remove(_keyPendingAvatarPath);
    await _box.write(_keyFaceIdEnabled, false);
  }

  Future<void> clearAll() async {
    await clearSession();
    _logs = [];
    await _box.erase();
    try {
      await _secure.deleteAll();
    } catch (_) {}
    _vaultKeyB64 = null;
    _deviceId = null;
    await _ensureVaultKey();
    await _ensureDeviceId();
  }
}
