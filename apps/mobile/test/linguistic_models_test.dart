import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/linguistics/linguistic_models.dart';

void main() {
  group('Hlang linguistic domain', () {
    test('supports multiple senses for one lexical entry', () {
      const item = LinguisticItem(
        id: 'item-water',
        type: LinguisticItemType.lexicalEntry,
        languageCode: 'fr',
        text: 'eau',
      );
      const senses = [
        LinguisticSense(
          id: 'sense-1',
          itemId: 'item-water',
          definition: 'Liquide que l’on boit.',
          partOfSpeech: 'nom',
        ),
        LinguisticSense(
          id: 'sense-2',
          itemId: 'item-water',
          definition: 'Étendue d’eau.',
          partOfSpeech: 'nom',
        ),
      ];

      expect(senses, hasLength(2));
      expect(senses.every((sense) => sense.itemId == item.id), isTrue);
    });

    test('allows examples when only one language version is known', () {
      const targetOnly = LinguisticExample(
        id: 'example-1',
        itemId: 'item-1',
        targetLanguageCode: 'bba',
        targetText: 'Texte connu dans la langue cible.',
      );

      expect(targetOnly.sourceText, isNull);
      expect(targetOnly.targetText, isNotEmpty);
    });

    test('keeps translation proposal status explicit', () {
      const proposal = Translation(
        id: 'translation-1',
        itemId: 'item-1',
        languageCode: 'bba',
        text: 'Proposition communautaire',
        status: TranslationStatus.underReview,
        dialectId: 'dialect-north',
        orthographyId: 'orthography-v1',
      );

      expect(proposal.status, TranslationStatus.underReview);
      expect(proposal.dialectId, 'dialect-north');
      expect(proposal.orthographyId, 'orthography-v1');
    });

    test('models relationships independently from lexical entries', () {
      const relation = LinguisticRelation(
        id: 'relation-1',
        fromItemId: 'animal',
        toItemId: 'habitat',
        kind: RelationKind.usedIn,
      );

      expect(relation.kind, RelationKind.usedIn);
      expect(relation.fromItemId, isNot(relation.toItemId));
    });

    test('supports language and orthography configuration without hardcoding Bariba', () {
      const language = Language(
        code: 'fon',
        name: 'Fon',
        endonym: 'Fɔngbè',
      );
      const orthography = Orthography(
        id: 'fon-standard-v1',
        languageCode: 'fon',
        name: 'Orthographe de référence',
        version: '1.0',
        isDefault: true,
      );

      expect(language.code, 'fon');
      expect(orthography.languageCode, language.code);
      expect(orthography.isDefault, isTrue);
    });
  });
}
