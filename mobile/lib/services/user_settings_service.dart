import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'api_service.dart';

class UserSettingsService extends ChangeNotifier {
  static final UserSettingsService instance = UserSettingsService._internal();
  UserSettingsService._internal();

  String _name = '';
  bool _notificationsEnabled = true;
  String _exportFormat = 'PNG (High Quality)';
  String _exportQuality = '2160p'; // '1080p' or '2160p'
  String _defaultCanvasBgColor = '#FFFFFF';
  bool _autoSaveDrafts = true;
  bool _isDarkMode = false;
  List<String> _favoriteTemplateIds = [];
  List<String> _unlockedTemplateIds = [];
  bool _hasSeenOnboarding = false;
  bool _isGuest = false;

  String get name => _name;
  bool get notificationsEnabled => _notificationsEnabled;
  String get exportFormat => _exportFormat;
  String get exportQuality => _exportQuality;
  double get exportPixelRatio => _exportQuality == '2160p' ? 2.0 : 1.0;
  String get defaultCanvasBgColor => _defaultCanvasBgColor;
  bool get showAlignmentGuides => true;
  bool get autoSaveDrafts => _autoSaveDrafts;
  bool get isDarkMode => _isDarkMode;
  List<String> get favoriteTemplateIds => _favoriteTemplateIds;
  List<String> get unlockedTemplateIds => _unlockedTemplateIds;
  bool get hasSeenOnboarding => _hasSeenOnboarding;
  bool get isGuest => _isGuest;

  bool isTemplateUnlocked(String templateId) {
    if (templateId == 'new') return true;
    return _unlockedTemplateIds.contains(templateId);
  }

  Future<void> unlockTemplate(String templateId) async {
    if (!_unlockedTemplateIds.contains(templateId)) {
      _unlockedTemplateIds.add(templateId);
      notifyListeners();
      await _save();
    }
  }

  Future<void> init() async {
    try {
      final file = await _getConfigFile();
      if (await file.exists()) {
        final data = json.decode(await file.readAsString());
        if (data is Map<String, dynamic>) {
          _name = data['name'] ?? _name;
          _notificationsEnabled = data['notificationsEnabled'] ?? _notificationsEnabled;
          _exportFormat = data['exportFormat'] ?? _exportFormat;
          _exportQuality = data['exportQuality'] ?? _exportQuality;
          _defaultCanvasBgColor = data['defaultCanvasBgColor'] ?? _defaultCanvasBgColor;
          _autoSaveDrafts = data['autoSaveDrafts'] ?? _autoSaveDrafts;
          _isDarkMode = data['isDarkMode'] ?? _isDarkMode;
          if (data['favoriteTemplateIds'] != null) {
            _favoriteTemplateIds = List<String>.from(data['favoriteTemplateIds']);
          }
          if (data['unlockedTemplateIds'] != null) {
            _unlockedTemplateIds = List<String>.from(data['unlockedTemplateIds']);
          }
          _hasSeenOnboarding = data['hasSeenOnboarding'] ?? _hasSeenOnboarding;
          _isGuest = data['isGuest'] ?? _isGuest;
          notifyListeners();
        }
      }
    } catch (_) {
      // Keep defaults on error
    }
  }

  Future<File> _getConfigFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/user_settings.json');
  }

  Future<void> _save() async {
    try {
      final file = await _getConfigFile();
      final data = {
        'name': _name,
        'notificationsEnabled': _notificationsEnabled,
        'exportFormat': _exportFormat,
        'exportQuality': _exportQuality,
        'defaultCanvasBgColor': _defaultCanvasBgColor,
        'autoSaveDrafts': _autoSaveDrafts,
        'isDarkMode': _isDarkMode,
        'favoriteTemplateIds': _favoriteTemplateIds,
        'unlockedTemplateIds': _unlockedTemplateIds,
        'hasSeenOnboarding': _hasSeenOnboarding,
        'isGuest': _isGuest,
      };
      await file.writeAsString(json.encode(data));
    } catch (_) {
      // Ignore save error
    }
  }

  Future<void> setName(String newName) async {
    _name = newName.trim();
    notifyListeners();
    await _save();
  }

  Future<void> toggleNotifications(bool enabled) async {
    _notificationsEnabled = enabled;
    notifyListeners();
    await _save();
  }

  Future<void> setExportFormat(String format) async {
    _exportFormat = format;
    notifyListeners();
    await _save();
  }

  Future<void> setExportQuality(String quality) async {
    _exportQuality = quality;
    notifyListeners();
    await _save();
  }

  Future<void> setDefaultCanvasBgColor(String hex) async {
    _defaultCanvasBgColor = hex;
    notifyListeners();
    await _save();
  }

  Future<void> toggleAutoSaveDrafts(bool enabled) async {
    _autoSaveDrafts = enabled;
    notifyListeners();
    await _save();
  }

  Future<int> getCacheSizeBytes() async {
    int total = 0;
    try {
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        await for (final entity in tempDir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            total += await entity.length();
          }
        }
      }
    } catch (_) {}
    return total;
  }

  Future<void> clearTempCache() async {
    try {
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        await for (final entity in tempDir.list(recursive: false, followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> toggleDarkMode(bool enabled) async {
    _isDarkMode = enabled;
    notifyListeners();
    await _save();
  }

  Future<void> toggleFavorite(String templateId) async {
    final isRemoving = _favoriteTemplateIds.contains(templateId);
    if (isRemoving) {
      _favoriteTemplateIds.remove(templateId);
    } else {
      _favoriteTemplateIds.add(templateId);
    }
    notifyListeners();
    await _save();
    ApiService.trackTemplateAction(templateId, isRemoving ? 'unfavorite' : 'favorite');
  }

  Future<void> setHasSeenOnboarding(bool value) async {
    _hasSeenOnboarding = value;
    notifyListeners();
    await _save();
  }

  Future<void> setGuest(bool value) async {
    _isGuest = value;
    notifyListeners();
    await _save();
  }
}
