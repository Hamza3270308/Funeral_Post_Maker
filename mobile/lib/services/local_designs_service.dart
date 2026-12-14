import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/template.dart';

class LocalDesignsService {
  LocalDesignsService._();
  static final LocalDesignsService instance = LocalDesignsService._();

  static const String _fileName = 'user_saved_designs.json';

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<List<Template>> getSavedDesigns() async {
    try {
      final file = await _getStorageFile();
      if (!await file.exists()) return [];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return [];
      final List<dynamic> decoded = json.decode(raw);
      return decoded
          .whereType<Map<String, dynamic>>()
          .map((item) => Template.fromJson(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeDesigns(List<Template> designs) async {
    final file = await _getStorageFile();
    final encoded = json.encode(designs.map((t) => t.toJson()).toList());
    await file.writeAsString(encoded);
  }

  /// Saves or updates a user design strictly on the local device.
  /// Never sends user designs to the admin server.
  Future<Template> saveDesign(Template template) async {
    final designs = await getSavedDesigns();
    final cloned = Template.fromJson(template.toJson());
    cloned.status = 'draft';
    cloned.thumbnailUrl = '';

    final normalizedTitle = cloned.title.trim().toLowerCase();
    int existingIndex = -1;

    if (cloned.id.startsWith('local_')) {
      existingIndex = designs.indexWhere((d) => d.id == cloned.id);
    }
    if (existingIndex == -1 && normalizedTitle.isNotEmpty) {
      existingIndex = designs.indexWhere(
        (d) => d.title.trim().toLowerCase() == normalizedTitle,
      );
    }

    if (existingIndex != -1) {
      cloned.id = designs[existingIndex].id;
      designs[existingIndex] = cloned;
    } else {
      cloned.id = 'local_${DateTime.now().millisecondsSinceEpoch}';
      designs.insert(0, cloned);
    }

    await _writeDesigns(designs);
    return cloned;
  }

  Future<void> deleteDesign(String id) async {
    final designs = await getSavedDesigns();
    designs.removeWhere((d) => d.id == id);
    await _writeDesigns(designs);
  }
}
