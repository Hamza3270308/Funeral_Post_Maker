// ignore_for_file: avoid_print
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/template.dart';

/// Read-only access to published admin templates.
/// User designs are saved locally on the device (LocalDesignsService)
/// and are never sent to this server.
class ApiService {
  // 10.0.2.2 is for Android emulator, 127.0.0.1 is for iOS simulator.
  static String baseUrl = 'https://q14c5cff8kaukmncrx1w60rf.31.97.48.137.sslip.io';
  static const String userTagPrefix = 'user:';

  static bool isUserSavedTemplate(Template template) {
    final thumb = template.thumbnailUrl.trim().toLowerCase();
    if (thumb.startsWith(userTagPrefix)) return true;
    // Also filter out legacy mobile-saved untagged templates (whose titles aren't official "Template X" admin templates)
    final titleLower = template.title.trim().toLowerCase();
    final isOfficialTemplateTitle = RegExp(r'^template\s*\d+$').hasMatch(titleLower);
    if (!isOfficialTemplateTitle && template.status == 'draft' && thumb.isEmpty) {
      return true;
    }
    return false;
  }

  static String resolveImageUrl(String url) {
    if (url.isEmpty) return url;
    // Only server asset paths are resolved against the backend.
    // Absolute local file paths (user designs saved on-device) stay local.
    if (url.startsWith('/uploads/') || url.startsWith('/flowers/')) {
      return '$baseUrl$url';
    }
    
    // Replace hardcoded localhost IPs from the web dashboard with the emulator's backend URL
    if (url.startsWith('http://127.0.0.1:5001')) {
      return url.replaceFirst('http://127.0.0.1:5001', baseUrl);
    }
    if (url.startsWith('http://localhost:5001')) {
      return url.replaceFirst('http://localhost:5001', baseUrl);
    }
    if (url.startsWith('http://localhost:3000')) {
      return url.replaceFirst('http://localhost:3000', baseUrl);
    }
    if (url.startsWith('http://127.0.0.1:3000')) {
      return url.replaceFirst('http://127.0.0.1:3000', baseUrl);
    }
    
    return url;
  }

  /// Fetches only published ('active') admin templates (excludes drafts and user-saved templates)
  static Future<List<Template>> fetchTemplates() async {
    try {
      final response = await http.get(Uri.parse('$baseUrl/api/templates'));
      
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data
            .map((json) => Template.fromJson(json))
            .where((t) => t.status == 'active' && !isUserSavedTemplate(t))
            .toList();
      } else {
        throw Exception('Failed to load templates: Server responded with status ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Network error connecting to $baseUrl: $e');
    }
  }

  /// Records template engagement ('view', 'download', 'favorite', 'unfavorite') for Trending/Popular sorting.
  static Future<void> trackTemplateAction(String templateId, String action) async {
    if (templateId.isEmpty || templateId == 'new' || templateId.startsWith('local_')) return;
    try {
      await http.post(
        Uri.parse('$baseUrl/api/templates/$templateId/track'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'action': action}),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      // Non-blocking analytics call; ignore network errors silently
    }
  }
}
