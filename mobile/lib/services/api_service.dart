// ignore_for_file: avoid_print
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../models/template.dart';

class ApiService {
  // 10.0.2.2 is for Android emulator, 127.0.0.1 is for iOS simulator.
  static String baseUrl = 'https://q14c5cff8kaukmncrx1w60rf.31.97.48.137.sslip.io';
  static const String userTagPrefix = 'user:';

  static String getUserTag(String emailOrUid) {
    return '$userTagPrefix${emailOrUid.trim().toLowerCase()}';
  }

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
    if (url.startsWith('/')) {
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

  /// Fetches templates saved specifically by the logged-in user (matched by email or UID)
  static Future<List<Template>> fetchUserTemplates({
    String? email,
    String? uid,
  }) async {
    try {
      final validTags = <String>{};
      if (email != null && email.trim().isNotEmpty) {
        validTags.add(getUserTag(email));
      }
      if (uid != null && uid.trim().isNotEmpty) {
        validTags.add(getUserTag(uid));
      }
      if (validTags.isEmpty) return [];

      final response = await http.get(Uri.parse('$baseUrl/api/templates/admin'));
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data
            .map((json) => Template.fromJson(json))
            .where((t) => validTags.contains(t.thumbnailUrl.trim().toLowerCase()))
            .toList();
      } else {
        throw Exception('Failed to load user designs: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Network error loading user designs: $e');
    }
  }

  /// Uploads a local image file (portrait photo or custom background) to the server
  static Future<String?> uploadImageFile(String filePath) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final lower = filePath.toLowerCase();
        MediaType mediaType = MediaType('image', 'jpeg');
        if (lower.endsWith('.png')) {
          mediaType = MediaType('image', 'png');
        } else if (lower.endsWith('.webp')) {
          mediaType = MediaType('image', 'webp');
        }

        final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/api/upload'));
        request.files.add(
          await http.MultipartFile.fromPath(
            'file',
            filePath,
            contentType: mediaType,
          ),
        );
        final streamedResponse = await request.send();
        final response = await http.Response.fromStream(streamedResponse);
        if (response.statusCode == 200 || response.statusCode == 201) {
          final Map<String, dynamic> body = json.decode(response.body);
          final uploadedUrl = body['url'] as String?;
          if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
            return uploadedUrl;
          }
        }
      } catch (e) {
        print('ERROR UPLOADING IMAGE FILE (attempt ${attempt + 1}): $e');
      }
    }
    return null;
  }

  /// Saves a template under the signed-in user's account.
  /// If a template with the same title already exists in the user's account, replaces/updates it.
  /// Otherwise creates a new template under the user's account.
  static Future<bool> saveUserTemplate(
    Template template, {
    required String userKey,
    String? email,
    String? uid,
  }) async {
    try {
      final userTag = getUserTag(userKey);
      final Map<String, dynamic> data = template.toJson();
      data.remove('_id');
      data['status'] = 'draft';
      data['thumbnailUrl'] = userTag;

      // Check existing user templates to see if one with the same title already exists
      Template? existingSameTitle;
      try {
        final userTemplates = await fetchUserTemplates(
          email: email ?? userKey,
          uid: uid ?? userKey,
        );
        final targetTitle = template.title.trim().toLowerCase();
        final matches = userTemplates
            .where((t) => t.title.trim().toLowerCase() == targetTitle)
            .toList();
        if (matches.isNotEmpty) {
          // Prefer matching the exact template.id if the user opened it from My Designs
          existingSameTitle = matches.firstWhere(
            (t) => t.id == template.id && template.id.isNotEmpty,
            orElse: () => matches.first,
          );
        }
      } catch (e) {
        print('Non-fatal warning checking existing user templates: $e');
      }

      if (existingSameTitle != null && existingSameTitle.id.isNotEmpty) {
        final response = await http.put(
          Uri.parse('$baseUrl/api/templates/${existingSameTitle.id}'),
          headers: {'Content-Type': 'application/json'},
          body: json.encode(data),
        );
        print('SERVER RESPONSE (REPLACE USER TEMPLATE): ${response.statusCode} - ${response.body}');
        if (response.statusCode == 200 || response.statusCode == 201) {
          template.id = existingSameTitle.id;
          template.thumbnailUrl = userTag;
          return true;
        }
      }

      final response = await http.post(
        Uri.parse('$baseUrl/api/templates'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(data),
      );
      print('SERVER RESPONSE (SAVE USER TEMPLATE): ${response.statusCode} - ${response.body}');
      if (response.statusCode == 200 || response.statusCode == 201) {
        try {
          final Map<String, dynamic> savedJson = json.decode(response.body);
          if (savedJson['_id'] != null) {
            template.id = savedJson['_id'].toString();
          }
          template.thumbnailUrl = userTag;
        } catch (_) {}
        return true;
      }
      return false;
    } catch (e) {
      print('ERROR SAVING USER TEMPLATE: $e');
      return false;
    }
  }

  static Future<bool> createTemplate(Template template) async {
    try {
      final Map<String, dynamic> data = template.toJson();
      data.remove('_id'); // Remove original unique ID so MongoDB auto-generates a new unique entry
      
      final response = await http.post(
        Uri.parse('$baseUrl/api/templates'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(data),
      );
      print('SERVER RESPONSE: ${response.statusCode} - ${response.body}');
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      print('ERROR CREATING TEMPLATE: $e');
      return false;
    }
  }

  static Future<bool> updateTemplate(Template template) async {
    try {
      final Map<String, dynamic> data = template.toJson();
      data.remove('_id'); // Strip ID from payload body to avoid Mongoose immutable path error
      
      final response = await http.put(
        Uri.parse('$baseUrl/api/templates/${template.id}'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(data),
      );
      print('SERVER RESPONSE: ${response.statusCode} - ${response.body}');
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      print('ERROR UPDATING TEMPLATE: $e');
      return false;
    }
  }

  static Future<bool> deleteTemplate(String id) async {
    try {
      final response = await http.delete(
        Uri.parse('$baseUrl/api/templates/$id'),
      );
      print('SERVER RESPONSE DELETE: ${response.statusCode}');
      return response.statusCode == 200 || response.statusCode == 204;
    } catch (e) {
      print('ERROR DELETING TEMPLATE: $e');
      return false;
    }
  }

  /// Records template engagement ('view', 'download', 'favorite', 'unfavorite') for Trending/Popular sorting.
  static Future<void> trackTemplateAction(String templateId, String action) async {
    if (templateId.isEmpty || templateId == 'new') return;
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
