import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nano_banana_example/prompts/sticker_prompt.dart';
import 'package:nano_banana_example/services/nano_banana_service.dart';
import 'package:nano_banana_example/services/sticker_service.dart';

final _pngCover = Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
final _jpegCover = Uint8List.fromList(const [0xFF, 0xD8, 0xFF, 0xE0, 4, 5, 6]);

/// A generateContent response as the endpoint sends it.
Map<String, Object?> _response(
  List<Map<String, Object?>> parts, {
  String? finishReason,
}) => {
  'candidates': [
    {
      'content': {'role': 'model', 'parts': parts},
      'finishReason': ?finishReason,
    },
  ],
};

Matcher _failsWith(String text) => throwsA(
  isA<NanoBananaException>().having(
    (e) => e.message,
    'message',
    contains(text),
  ),
);

void main() {
  group('stickerRequest', () {
    test('asks for a transparent background alongside the image', () {
      expect(stickerRequest(_pngCover)['generationConfig'], {
        'responseModalities': ['TEXT', 'IMAGE'],
        'imageConfig': {'background': 'TRANSPARENT'},
      });
    });

    test('sends the sticker prompt and the cover as base64', () {
      expect(stickerRequest(_pngCover)['contents'], [
        {
          'role': 'user',
          'parts': [
            {'text': stickerPrompt},
            {
              'inlineData': {'mimeType': 'image/png', 'data': 'iVBORwECAw=='},
            },
          ],
        },
      ]);
    });

    test('labels a JPEG cover as JPEG', () {
      final contents = stickerRequest(_jpegCover)['contents']! as List<Object?>;
      final parts = (contents.single! as Map<String, Object?>)['parts'];
      expect((parts! as List<Object?>).last, {
        'inlineData': {'mimeType': 'image/jpeg', 'data': '/9j/4AQFBg=='},
      });
    });
  });

  group('stickerFrom', () {
    test('returns the image the model drew', () {
      final sticker = stickerFrom(
        _response([
          {'text': 'Here is your sticker.'},
          {
            'inlineData': {'mimeType': 'image/png', 'data': 'BwgJ'},
          },
        ]),
      );

      expect(sticker, [7, 8, 9]);
    });

    test('skips the draft images the model sends while thinking', () {
      final sticker = stickerFrom(
        _response([
          {
            'thought': true,
            'inlineData': {'mimeType': 'image/png', 'data': 'AQEB'},
          },
          {
            'inlineData': {'mimeType': 'image/png', 'data': 'BwgJ'},
          },
        ]),
      );

      expect(sticker, [7, 8, 9]);
    });

    test('reports why the model stopped and what it said instead', () {
      expect(
        () => stickerFrom(
          _response([
            {'text': 'I cannot cut that out.'},
          ], finishReason: 'IMAGE_SAFETY'),
        ),
        throwsA(
          isA<NanoBananaException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('no sticker'),
              contains('IMAGE_SAFETY'),
              contains('I cannot cut that out.'),
            ),
          ),
        ),
      );
    });

    test('reports a blocked request', () {
      expect(
        () => stickerFrom({
          'promptFeedback': {'blockReason': 'PROHIBITED_CONTENT'},
        }),
        _failsWith('blocked (PROHIBITED_CONTENT)'),
      );
    });

    test('reports a response with no candidates', () {
      expect(() => stickerFrom({}), _failsWith('no sticker'));
    });
  });
}
