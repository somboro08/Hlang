import 'package:flutter/material.dart';

import '../../core/api/learning_api.dart';
import '../../core/api/learning_repository.dart';
import '../../core/theme/hlang_theme.dart';

/// A normal editable text field enhanced with graphemes from the currently
/// published orthography. The platform keyboard remains available at all times.
class LinguisticTextField extends StatefulWidget {
  const LinguisticTextField({
    required this.controller,
    required this.languageCode,
    this.repository,
    this.hintText,
    this.minLines = 1,
    this.maxLines = 1,
    this.textCapitalization = TextCapitalization.none,
    this.onChanged,
    this.enabled = true,
    super.key,
  });

  final TextEditingController controller;
  final String languageCode;
  final LearningRepository? repository;
  final String? hintText;
  final int minLines;
  final int maxLines;
  final TextCapitalization textCapitalization;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  @override
  State<LinguisticTextField> createState() => _LinguisticTextFieldState();
}

class _LinguisticTextFieldState extends State<LinguisticTextField> {
  late final LearningRepository _repository;
  late final bool _ownsRepository;
  late final FocusNode _focusNode;
  late Future<LearningReference> _referenceFuture;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _ownsRepository = widget.repository == null;
    _repository = widget.repository ?? LearningRepository(api: LearningApi());
    _focusNode = FocusNode()..addListener(_handleFocusChange);
    _loadReference();
  }

  @override
  void didUpdateWidget(covariant LinguisticTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.languageCode != widget.languageCode) {
      _loadReference();
    }
  }

  void _loadReference() {
    _referenceFuture = _repository.getReference(languageCode: widget.languageCode);
  }

  void _handleFocusChange() {
    if (!mounted || _focused == _focusNode.hasFocus) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_handleFocusChange)
      ..dispose();
    if (_ownsRepository) _repository.close();
    super.dispose();
  }

  void _insertGrapheme(String grapheme) {
    final oldValue = widget.controller.value;
    final selection = oldValue.selection;
    final start = selection.isValid
        ? selection.start.clamp(0, oldValue.text.length).toInt()
        : oldValue.text.length;
    final end = selection.isValid
        ? selection.end.clamp(start, oldValue.text.length).toInt()
        : oldValue.text.length;
    final updatedText = oldValue.text.replaceRange(start, end, grapheme);
    final caret = start + grapheme.length;
    widget.controller.value = TextEditingValue(
      text: updatedText,
      selection: TextSelection.collapsed(offset: caret),
      composing: TextRange.empty,
    );
    widget.onChanged?.call(updatedText);
    FocusScope.of(context).requestFocus(_focusNode);
  }

  List<LearningGrapheme> _usableGraphemes(LearningReference reference) {
    final seen = <String>{};
    return reference.graphemes.where((item) {
      final value = item.grapheme.trim();
      return value.isNotEmpty && value == item.grapheme && seen.add(value);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        enabled: widget.enabled,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        textCapitalization: widget.textCapitalization,
        onChanged: widget.onChanged,
        decoration: InputDecoration(hintText: widget.hintText),
      ),
      if (_focused)
        FutureBuilder<LearningReference>(
          future: _referenceFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.only(top: 9),
                child: LinearProgressIndicator(minHeight: 2, color: HlangColors.blue),
              );
            }
            if (snapshot.hasError) {
              return const _KeyboardHint(
                message: 'Clavier natif disponible. Les caractères validés seront proposés lorsque le référentiel sera accessible.',
              );
            }
            final graphemes = _usableGraphemes(snapshot.data!);
            if (graphemes.isEmpty) {
              return const _KeyboardHint(
                message: 'Aucun caractère supplémentaire n’est encore publié pour cette orthographe. Tu peux utiliser le clavier de ton appareil.',
              );
            }
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: HlangColors.blueTint,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: HlangColors.blueSoft),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.keyboard_alt_outlined, size: 16, color: HlangColors.blue),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Caractères validés · ${snapshot.data!.orthography?.name ?? 'orthographe publiée'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: HlangColors.ink,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: graphemes.map((item) => Semantics(
                        button: true,
                        label: item.displayName == null
                            ? 'Insérer ${item.grapheme}'
                            : 'Insérer ${item.displayName}, ${item.grapheme}',
                        child: Tooltip(
                          message: [
                            if (item.displayName?.isNotEmpty == true) item.displayName!,
                            if (item.phoneme?.isNotEmpty == true) item.phoneme!,
                            if (item.exampleText?.isNotEmpty == true) item.exampleText!,
                          ].join(' · ').isEmpty
                              ? 'Insérer ${item.grapheme}'
                              : [
                                  if (item.displayName?.isNotEmpty == true) item.displayName!,
                                  if (item.phoneme?.isNotEmpty == true) item.phoneme!,
                                  if (item.exampleText?.isNotEmpty == true) item.exampleText!,
                                ].join(' · '),
                          child: OutlinedButton(
                            onPressed: () => _insertGrapheme(item.grapheme),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: HlangColors.ink,
                              side: const BorderSide(color: HlangColors.blueSoft),
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                              minimumSize: const Size(42, 42),
                              tapTargetSize: MaterialTapTargetSize.padded,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: Text(
                              item.grapheme,
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      )).toList(growable: false),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Les touches insèrent les graphèmes dans le texte sans remplacer le clavier habituel.',
                      style: TextStyle(fontSize: 10, color: HlangColors.secondaryInk),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
    ],
  );
}

class _KeyboardHint extends StatelessWidget {
  const _KeyboardHint({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      message,
      style: const TextStyle(fontSize: 11, height: 1.4, color: HlangColors.secondaryInk),
    ),
  );
}
