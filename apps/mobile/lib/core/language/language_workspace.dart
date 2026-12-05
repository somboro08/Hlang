/// Language configuration for one Hlang workspace.
///
/// Language identity and orthography settings are data, not UI constants, so
/// additional languages and dialects can be introduced without new screens.
class LanguageDefinition {
  const LanguageDefinition({required this.code, required this.name, this.endonym});
  final String code;
  final String name;
  final String? endonym;
}

class LanguageWorkspace {
  const LanguageWorkspace({
    required this.source,
    required this.target,
    this.dialectCode,
    this.orthographyVersion,
  });

  final LanguageDefinition source;
  final LanguageDefinition target;
  final String? dialectCode;
  final String? orthographyVersion;

  static const initial = LanguageWorkspace(
    source: LanguageDefinition(code: 'fr', name: 'Français'),
    target: LanguageDefinition(code: 'bba', name: 'Bariba'),
  );
}
