import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';

class LearningSection {
  const LearningSection({required this.title, required this.body, this.examples = const []});
  final String title;
  final String body;
  final List<String> examples;

  Map<String, dynamic> toJson() => {
    'title': title,
    'body': body,
    'examples': examples,
  };

  factory LearningSection.fromJson(Map<String, dynamic> json) => LearningSection(
    title: json['title'] as String? ?? '',
    body: json['body'] as String? ?? '',
    examples: (json['examples'] as List<dynamic>? ?? const []).map((value) => value.toString()).toList(growable: false),
  );
}

class LearningUnit {
  const LearningUnit({
    required this.id,
    required this.languageCode,
    required this.slug,
    required this.type,
    required this.title,
    required this.summary,
    required this.level,
    required this.estimatedMinutes,
    required this.sections,
    required this.version,
    this.orthographyId,
  });

  final String id;
  final String languageCode;
  final String slug;
  final String type;
  final String title;
  final String summary;
  final String level;
  final int estimatedMinutes;
  final List<LearningSection> sections;
  final int version;
  final String? orthographyId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'language_code': languageCode,
    'slug': slug,
    'type': type,
    'title': title,
    'summary': summary,
    'level': level,
    'estimated_minutes': estimatedMinutes,
    'sections': sections.map((section) => section.toJson()).toList(),
    'version': version,
    if (orthographyId != null) 'orthography_id': orthographyId,
  };

  factory LearningUnit.fromJson(Map<String, dynamic> json) => LearningUnit(
    id: json['id'] as String,
    languageCode: json['language_code'] as String,
    slug: json['slug'] as String,
    type: json['type'] as String,
    title: json['title'] as String,
    summary: json['summary'] as String? ?? '',
    level: json['level'] as String? ?? 'beginner',
    estimatedMinutes: json['estimated_minutes'] as int? ?? 5,
    sections: (json['sections'] as List<dynamic>? ?? const [])
        .map((entry) => LearningSection.fromJson(Map<String, dynamic>.from(entry as Map)))
        .toList(growable: false),
    version: json['version'] as int? ?? 1,
    orthographyId: json['orthography_id'] as String?,
  );
}

class LearningOrthography {
  const LearningOrthography({required this.id, required this.name, required this.version, this.notes});
  final String id;
  final String name;
  final String version;
  final String? notes;

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'version': version,
    if (notes != null) 'notes': notes,
  };

  factory LearningOrthography.fromJson(Map<String, dynamic> json) => LearningOrthography(
    id: json['id'] as String,
    name: json['name'] as String,
    version: json['version'] as String,
    notes: json['notes'] as String?,
  );
}

class LearningGrapheme {
  const LearningGrapheme({
    required this.id,
    required this.grapheme,
    required this.sortOrder,
    this.phoneme,
    this.displayName,
    this.exampleText,
    this.exampleTranslation,
  });
  final String id;
  final String grapheme;
  final int sortOrder;
  final String? phoneme;
  final String? displayName;
  final String? exampleText;
  final String? exampleTranslation;

  Map<String, dynamic> toJson() => {
    'id': id, 'grapheme': grapheme, 'sort_order': sortOrder,
    if (phoneme != null) 'phoneme': phoneme,
    if (displayName != null) 'display_name': displayName,
    if (exampleText != null) 'example_text': exampleText,
    if (exampleTranslation != null) 'example_translation': exampleTranslation,
  };

  factory LearningGrapheme.fromJson(Map<String, dynamic> json) => LearningGrapheme(
    id: json['id'] as String,
    grapheme: json['grapheme'] as String,
    sortOrder: json['sort_order'] as int? ?? 0,
    phoneme: json['phoneme'] as String?,
    displayName: json['display_name'] as String?,
    exampleText: json['example_text'] as String?,
    exampleTranslation: json['example_translation'] as String?,
  );
}

class LearningRule {
  const LearningRule({
    required this.id,
    required this.slug,
    required this.title,
    required this.explanation,
    required this.examples,
    required this.sortOrder,
  });
  final String id;
  final String slug;
  final String title;
  final String explanation;
  final List<String> examples;
  final int sortOrder;

  Map<String, dynamic> toJson() => {
    'id': id, 'slug': slug, 'title': title, 'explanation': explanation,
    'examples': examples, 'sort_order': sortOrder,
  };

  factory LearningRule.fromJson(Map<String, dynamic> json) => LearningRule(
    id: json['id'] as String,
    slug: json['slug'] as String,
    title: json['title'] as String,
    explanation: json['explanation'] as String,
    examples: (json['examples'] as List<dynamic>? ?? const []).map((value) => value.toString()).toList(growable: false),
    sortOrder: json['sort_order'] as int? ?? 0,
  );
}

class LearningReference {
  const LearningReference({this.orthography, this.graphemes = const [], this.rules = const []});
  final LearningOrthography? orthography;
  final List<LearningGrapheme> graphemes;
  final List<LearningRule> rules;

  Map<String, dynamic> toJson() => {
    if (orthography != null) 'orthography': orthography!.toJson(),
    'graphemes': graphemes.map((item) => item.toJson()).toList(),
    'rules': rules.map((item) => item.toJson()).toList(),
  };

  factory LearningReference.fromJson(Map<String, dynamic> json) {
    final rawOrthography = json['orthography'];
    return LearningReference(
      orthography: rawOrthography is Map
          ? LearningOrthography.fromJson(Map<String, dynamic>.from(rawOrthography))
          : null,
      graphemes: (json['graphemes'] as List<dynamic>? ?? const [])
          .map((entry) => LearningGrapheme.fromJson(Map<String, dynamic>.from(entry as Map)))
          .toList(growable: false),
      rules: (json['rules'] as List<dynamic>? ?? const [])
          .map((entry) => LearningRule.fromJson(Map<String, dynamic>.from(entry as Map)))
          .toList(growable: false),
    );
  }
}

class LearningApiException implements Exception {
  const LearningApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class LearningApi {
  LearningApi({http.Client? client, String baseUrl = ApiConfig.baseUrl})
      : _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final http.Client _client;
  final Uri _baseUri;

  Future<List<LearningUnit>> listUnits({
    required String languageCode,
    String? type,
    String? level,
  }) async {
    final uri = _baseUri.resolve('/v1/learning/units').replace(queryParameters: {
      'language_code': languageCode,
      if (type != null && type.isNotEmpty) 'type': type,
      if (level != null && level.isNotEmpty) 'level': level,
    });
    final response = await _get(uri);
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('Expected learning units array');
      return decoded.map((entry) => LearningUnit.fromJson(Map<String, dynamic>.from(entry as Map))).toList(growable: false);
    } on Object catch (error) {
      throw LearningApiException('Le catalogue pédagogique est invalide : $error');
    }
  }

  Future<LearningUnit> getUnit({required String languageCode, required String slug}) async {
    final uri = _baseUri.resolve('/v1/learning/units/$slug').replace(
      queryParameters: {'language_code': languageCode},
    );
    final response = await _get(uri);
    try {
      return LearningUnit.fromJson(Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map));
    } on Object catch (error) {
      throw LearningApiException('La leçon reçue est invalide : $error');
    }
  }

  Future<LearningReference> getReference({required String languageCode}) async {
    final uri = _baseUri.resolve('/v1/learning/reference').replace(
      queryParameters: {'language_code': languageCode},
    );
    final response = await _get(uri);
    try {
      return LearningReference.fromJson(Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map));
    } on Object catch (error) {
      throw LearningApiException('Le référentiel linguistique est invalide : $error');
    }
  }

  Future<http.Response> _get(Uri uri) async {
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
    } on Exception catch (error) {
      throw LearningApiException('Impossible de joindre le portail pédagogique : $error');
    }
    if (response.statusCode != 200) {
      throw LearningApiException(
        'Le portail pédagogique est indisponible (statut ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    return response;
  }

  void close() => _client.close();
}
