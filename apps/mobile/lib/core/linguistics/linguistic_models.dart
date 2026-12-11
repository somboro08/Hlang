/// Language-agnostic linguistic domain primitives used by Hlang.
///
/// These models intentionally describe contributions and proposals separately
/// from community verification. They contain no Bariba-specific assumptions.
enum LinguisticItemType {
  lexicalEntry,
  phrase,
  sentence,
  passage,
  document,
  proverb,
  idiom,
  song,
  concept,
  imagePrompt,
}

enum TranslationStatus {
  draft,
  submitted,
  underReview,
  accepted,
  rejected,
  needsRevision,
}

enum RelationKind {
  refersTo,
  partOf,
  synonymOf,
  antonymOf,
  derivedFrom,
  relatedTo,
  usedIn,
  variantOf,
}

class Language {
  const Language({
    required this.code,
    required this.name,
    this.endonym,
    this.isActive = true,
  }) : assert(code != '');

  final String code;
  final String name;
  final String? endonym;
  final bool isActive;
}

class Dialect {
  const Dialect({
    required this.id,
    required this.languageCode,
    required this.name,
    this.region,
    this.description,
  });

  final String id;
  final String languageCode;
  final String name;
  final String? region;
  final String? description;
}

class Orthography {
  const Orthography({
    required this.id,
    required this.languageCode,
    required this.name,
    required this.version,
    this.isDefault = false,
    this.notes,
  });

  final String id;
  final String languageCode;
  final String name;
  final String version;
  final bool isDefault;
  final String? notes;
}

class LinguisticCategory {
  const LinguisticCategory({
    required this.id,
    required this.label,
    this.parentId,
    this.description,
    this.sortOrder = 0,
  });

  final String id;
  final String label;
  final String? parentId;
  final String? description;
  final int sortOrder;
}

class LinguisticItem {
  const LinguisticItem({
    required this.id,
    required this.type,
    required this.languageCode,
    required this.text,
    this.categoryId,
    this.parentItemId,
    this.description,
    this.createdBy,
    this.sourceReferenceId,
  }) : assert(id != '');

  final String id;
  final LinguisticItemType type;
  final String languageCode;
  final String text;
  final String? categoryId;
  final String? parentItemId;
  final String? description;
  final String? createdBy;
  final String? sourceReferenceId;
}

/// A single meaning of an entry. One entry may have many senses.
class LinguisticSense {
  const LinguisticSense({
    required this.id,
    required this.itemId,
    required this.definition,
    this.partOfSpeech,
    this.usageNote,
    this.dialectId,
    this.sortOrder = 0,
  });

  final String id;
  final String itemId;
  final String definition;
  final String? partOfSpeech;
  final String? usageNote;
  final String? dialectId;
  final int sortOrder;
}

/// A proposed rendering in another language, never an implicit ground truth.
class Translation {
  const Translation({
    required this.id,
    required this.itemId,
    required this.languageCode,
    required this.text,
    this.senseId,
    this.dialectId,
    this.orthographyId,
    this.status = TranslationStatus.draft,
    this.contributorId,
    this.confidenceNote,
  });

  final String id;
  final String itemId;
  final String languageCode;
  final String text;
  final String? senseId;
  final String? dialectId;
  final String? orthographyId;
  final TranslationStatus status;
  final String? contributorId;
  final String? confidenceNote;
}

/// Bilingual examples are deliberately nullable on either side: a contributor
/// may know an example in the target language without a French equivalent.
class LinguisticExample {
  const LinguisticExample({
    required this.id,
    required this.itemId,
    this.sourceLanguageCode,
    this.sourceText,
    this.targetLanguageCode,
    this.targetText,
    this.senseId,
    this.context,
    this.dialectId,
    this.contributorId,
  }) : assert(sourceText != null || targetText != null);

  final String id;
  final String itemId;
  final String? senseId;
  final String? sourceLanguageCode;
  final String? sourceText;
  final String? targetLanguageCode;
  final String? targetText;
  final String? context;
  final String? dialectId;
  final String? contributorId;
}

class LinguisticRelation {
  const LinguisticRelation({
    required this.id,
    required this.fromItemId,
    required this.toItemId,
    required this.kind,
    this.note,
    this.createdBy,
  }) : assert(fromItemId != toItemId);

  final String id;
  final String fromItemId;
  final String toItemId;
  final RelationKind kind;
  final String? note;
  final String? createdBy;
}

/// An alternate spelling or spoken form, scoped to its language and dialect.
class LinguisticVariant {
  const LinguisticVariant({
    required this.id,
    required this.itemId,
    required this.form,
    this.dialectId,
    this.orthographyId,
    this.kind = 'spelling',
    this.note,
  });

  final String id;
  final String itemId;
  final String form;
  final String? dialectId;
  final String? orthographyId;
  final String kind;
  final String? note;
}
