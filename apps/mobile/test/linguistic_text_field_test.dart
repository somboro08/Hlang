import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/learning_api.dart';
import 'package:hlang_mobile/core/api/learning_repository.dart';
import 'package:hlang_mobile/features/contribute/linguistic_text_field.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  LearningRepository repositoryWith(List<String> graphemes) {
    return LearningRepository(
      api: LearningApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((request) async {
          expect(request.url.path, '/v1/learning/reference');
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'orthography': {
                'id': 'orth-1',
                'name': 'Orthographe publiée',
                'version': '1.0',
              },
              'graphemes': [
                for (var i = 0; i < graphemes.length; i++)
                  {'id': 'g-$i', 'grapheme': graphemes[i], 'sort_order': i},
              ],
              'rules': [],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
    );
  }

  testWidgets('inserts a published grapheme at the current cursor', (tester) async {
    final controller = TextEditingController.fromValue(
      const TextEditingValue(
        text: 'ab',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    final repository = repositoryWith(['ɓ', 'gb']);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LinguisticTextField(
          controller: controller,
          languageCode: 'bba',
          repository: repository,
        ),
      ),
    ));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    controller.selection = const TextSelection.collapsed(offset: 1);

    expect(find.textContaining('Orthographe publiée'), findsOneWidget);
    expect(find.text('ɓ'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'ɓ'));
    await tester.pump();

    expect(controller.text, 'aɓb');
    expect(controller.selection, const TextSelection.collapsed(offset: 2));

    await tester.pumpWidget(const SizedBox.shrink());
    repository.close();
    controller.dispose();
  });

  testWidgets('replaces the selected text with a complete grapheme', (tester) async {
    final controller = TextEditingController.fromValue(
      const TextEditingValue(
        text: 'bonjour',
        selection: TextSelection(baseOffset: 1, extentOffset: 4),
      ),
    );
    final repository = repositoryWith(['gb']);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LinguisticTextField(
          controller: controller,
          languageCode: 'bba',
          repository: repository,
        ),
      ),
    ));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    controller.selection = const TextSelection(baseOffset: 1, extentOffset: 4);
    await tester.tap(find.widgetWithText(OutlinedButton, 'gb'));
    await tester.pump();

    expect(controller.text, 'bgbour');
    expect(controller.selection, const TextSelection.collapsed(offset: 3));

    await tester.pumpWidget(const SizedBox.shrink());
    repository.close();
    controller.dispose();
  });

  testWidgets('falls back to the native keyboard when no graphemes are published', (tester) async {
    final controller = TextEditingController();
    final repository = repositoryWith([]);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LinguisticTextField(
          controller: controller,
          languageCode: 'bba',
          repository: repository,
        ),
      ),
    ));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    expect(find.textContaining('Aucun caractère supplémentaire'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    repository.close();
    controller.dispose();
  });
}
