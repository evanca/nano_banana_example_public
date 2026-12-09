// A HACK! This is a workaround written to show Nano Banana 3 capabilities a
// day after it was out, BEFORE the official support of firebase_ai!
//
// Nano Banana 3 came out on 8 December 2026; this file was written on
// 9 December. Once firebase_ai can send `imageConfig.background`, replace this
// file with an ordinary `generateContent` call through firebase_ai.

import 'dart:convert';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../prompts/sticker_prompt.dart';
import 'nano_banana_service.dart';

/// Turns a finished cover into a transparent sticker of the act.
///
/// `imageConfig.background` is new in Nano Banana 3, and firebase_ai has no
/// field for it yet. So this posts the request the SDK would build, plus that
/// one field, to the same Firebase AI Logic endpoint with the same App Check
/// token.
class StickerService {
  StickerService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// The only model that can return a transparent background.
  static const String model = 'gemini-nano-banana-3';

  Future<Uint8List> makeSticker(Uint8List cover) async {
    final options = Firebase.app().options;
    final appCheckToken = await FirebaseAppCheck.instance.getToken();
    final response = await _client.post(
      Uri.https(
        'firebasevertexai.googleapis.com',
        'v1beta/projects/${options.projectId}/models/$model:generateContent',
      ),
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': options.apiKey,
        'X-Firebase-AppCheck': ?appCheckToken,
      },
      body: jsonEncode(stickerRequest(cover)),
    );
    if (response.statusCode != 200) {
      throw NanoBananaException(
        'The sticker request failed (${response.statusCode}). '
        '${response.body}',
      );
    }
    return stickerFrom(jsonDecode(response.body) as Map<String, Object?>);
  }
}

/// The generateContent body: the prompt, the cover and a transparent
/// background.
Map<String, Object?> stickerRequest(Uint8List cover) => {
  'contents': [
    {
      'role': 'user',
      'parts': [
        {'text': stickerPrompt},
        {
          'inlineData': {
            'mimeType': _mimeTypeOf(cover),
            'data': base64Encode(cover),
          },
        },
      ],
    },
  ],
  'generationConfig': {
    'responseModalities': ['TEXT', 'IMAGE'],
    'imageConfig': {'background': 'TRANSPARENT'},
  },
};

/// Reads the sticker out of a generateContent response.
///
/// Thinking can send draft images first, flagged `thought`; those are skipped.
Uint8List stickerFrom(Map<String, Object?> response) {
  if (response case {'promptFeedback': {'blockReason': final String reason}}) {
    throw NanoBananaException('The sticker request was blocked ($reason).');
  }

  final candidate = switch (response) {
    {'candidates': [final Map<String, Object?> first, ...]} => first,
    _ => const <String, Object?>{},
  };
  final parts = switch (candidate) {
    {'content': {'parts': final List<Object?> parts}} => parts,
    _ => const <Object?>[],
  };

  final said = <String>[];
  for (final part in parts) {
    switch (part) {
      case {'thought': true}:
        continue;
      case {'inlineData': {'data': final String data}}:
        return base64Decode(data);
      case {'text': final String text}:
        said.add(text.trim());
    }
  }

  final reason = candidate['finishReason'];
  throw NanoBananaException(
    [
      'The model returned no sticker.',
      if (reason != null) 'It stopped because: $reason.',
      if (said.isNotEmpty) 'It said: ${said.join(' ')}',
    ].join(' '),
  );
}

/// Generated covers come back as PNG or JPEG.
String _mimeTypeOf(Uint8List bytes) =>
    bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50
    ? 'image/png'
    : 'image/jpeg';
