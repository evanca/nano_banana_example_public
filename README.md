# Nano Banana CD Cover: step 6, the sticker

Turn a selfie into a 2000s-style CD cover, then peel the act off it as a
sticker. Nano Banana 3 cuts the people out of the finished cover onto a
transparent background and frames them in prismatic glitter foil.

**Where you are.** The app works end to end after step 5. This step adds one
button and one more call: the finished cover goes back to the model, and a
transparent PNG of the act comes back.

This branch is the finished step. Start on `05_design` and follow along, or read
it here beside the result.

```
git checkout 05_design
```

## Before you start: Nano Banana 3 and firebase_ai

> **A HACK!** The sticker call is a workaround written to show Nano Banana 3
> capabilities a day after it was out, BEFORE the official support of
> firebase_ai!

A transparent background is new in Nano Banana 3 (`gemini-nano-banana-3`). In a
`generateContent` request it is one field: `imageConfig.background`. Like every
image model, Nano Banana 3 runs on the paid tier only, so the project stays on
**Blaze**.

firebase_ai 5.2.0 cannot send that field yet. Its `ImageConfig` carries only
`aspectRatio` and `imageSize`, and the class is final, so you cannot extend it.

The call still goes through **Firebase AI Logic**. The sticker service posts to
the same endpoint the SDK uses, with the same API key and the same App Check
token, so App Check, billing and quotas work exactly as they do for the cover.
It skips only the Dart package: it writes the JSON body itself and adds the one
field. Once firebase_ai gains the field, this becomes an ordinary
`generateContent` call.

The direct call sends the headers a web build needs. On Android and iOS the SDK
also sends the app's identity for API keys restricted to it, and this service
does not, so run this step in Chrome.

## What you are building

Five files are new and four change.

| File | Change |
| --- | --- |
| `pubspec.yaml` | adds `http` |
| `lib/prompts/sticker_prompt.dart` | **new**: what to cut out, and the foil frame |
| `lib/services/sticker_service.dart` | **new**: the request, the response and the call |
| `lib/state/cover_controller.dart` | sticker state and `makeSticker()` |
| `lib/features/cover/widgets/sticker_sheet.dart` | **new**: the sticker on the sheet |
| `lib/features/cover/widgets/cover_actions.dart` | the *Make a sticker* button |
| `lib/features/cover/cover_page.dart` | puts the sticker under the plate specs |
| `test/sticker_service_test.dart` | **new**: the request and the response |
| `test/cover_controller_sticker_test.dart` | **new**: the sticker states |

---

## 1. The package

firebase_ai already pulls in `http`. Name it in `pubspec.yaml` so the app can
use it directly:

```yaml
  http: ^1.6.0
```

## 2. The prompt

Name only the subject. A "white background" in the prompt fights the
transparent background the request asks for and roughens the edges.

**New file `lib/prompts/sticker_prompt.dart`:**

```dart
/// Asks Nano Banana 3 to cut the act out of a finished cover.
///
/// It names only the subject. A "white background" here would fight the
/// transparent background the request asks for and roughen the edges.
const String stickerPrompt =
    'Extract only the people on the front cover of this CD spread onto a '
    'transparent background, as one centered standalone sticker. Give the '
    'sticker a prismatic glittery foil frame that follows their outline. '
    'Leave out the title, the tracklist, the background and everything else '
    'on the cover.';
```

## 3. The call

The request body and the response reading are plain functions, so the tests
can check them without Firebase. Thinking can return draft images before the
final one, flagged `thought`; the reader skips them.

**New file `lib/services/sticker_service.dart`:**

```dart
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
```

## 4. The state

In `lib/state/cover_controller.dart`, add a status next to `CoverStatus`:

```dart
enum StickerStatus { idle, cutting, ready, error }
```

Take the service in the constructor, so the tests can pass a fake:

```dart
  CoverController({
    ImagePicker? picker,
    NanoBananaService? service,
    StickerService? stickers,
  }) : _picker = picker ?? ImagePicker(),
       _service = service ?? NanoBananaService(),
       _stickers = stickers ?? StickerService();
```

Hold the sticker beside the draft. The button stays off until there is a cover
and no cut is under way, so a double click sends one paid request:

```dart
  /// The act cut out of the current cover, on a transparent background.
  Uint8List? _sticker;
  Uint8List? get sticker => _sticker;

  StickerStatus _stickerStatus = StickerStatus.idle;
  StickerStatus get stickerStatus => _stickerStatus;

  String? _stickerError;
  String? get stickerError => _stickerError;

  bool get canMakeSticker =>
      _draft?.image != null &&
      !isBusy &&
      _stickerStatus != StickerStatus.cutting;
```

A sticker belongs to one cover:

```dart
  /// A sticker belongs to one cover.
  void _resetSticker() {
    _sticker = null;
    _stickerError = null;
    _stickerStatus = StickerStatus.idle;
  }
```

Call `_resetSticker()` everywhere the draft is dropped: in `uploadSelfie()`,
`setSelfie()`, `generate()` and `clear()`.

Then the call itself. If a new cover started while the sticker was cut, the
result belongs to the old cover and is dropped:

```dart
  /// Cuts the act out of the finished cover. Nano Banana 3 only.
  Future<void> makeSticker() async {
    final cover = _draft?.image;
    if (cover == null || !canMakeSticker) return;

    _stickerStatus = StickerStatus.cutting;
    _sticker = null;
    _stickerError = null;
    notifyListeners();

    try {
      final sticker = await _stickers.makeSticker(cover);
      // A new cover started while this one was cut: the sticker is stale.
      if (!identical(_draft?.image, cover)) return;
      _sticker = sticker;
      _stickerStatus = StickerStatus.ready;
    } on Exception catch (e) {
      if (!identical(_draft?.image, cover)) return;
      _stickerError = '$e';
      _stickerStatus = StickerStatus.error;
    }
    notifyListeners();
  }
```

## 5. The button and the sheet

In `lib/features/cover/widgets/cover_actions.dart`, under *Download spread*:

```dart
        DashedAction(
          label: controller.stickerStatus == StickerStatus.cutting
              ? 'Cutting the sticker…'
              : 'Make a sticker',
          onPressed: controller.canMakeSticker ? controller.makeSticker : null,
          leading: const Icon(Icons.auto_awesome, size: 14, color: Press.ink),
        ),
```

The sticker is a transparent PNG, so the graph-paper grid shows around the act.

**New file `lib/features/cover/widgets/sticker_sheet.dart`:**

```dart
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../state/cover_controller.dart';
import '../../../theme/press_theme.dart';
import 'server_response.dart';

/// The act cut out of the cover, slapped on the sheet at a slight angle.
///
/// The PNG is transparent, so the graph-paper grid shows around the act.
class StickerSheet extends StatelessWidget {
  const StickerSheet({required this.controller, super.key});

  final CoverController controller;

  static const double _maxHeight = 340;

  @override
  Widget build(BuildContext context) {
    final body = switch (controller.stickerStatus) {
      StickerStatus.idle => null,
      StickerStatus.cutting => Text(
        'CUTTING THE STICKER…',
        style: Press.mono(size: 11, color: Press.blue, tracking: 0.22),
      ),
      StickerStatus.ready => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'STICKER · PRISMATIC FOIL',
            style: Press.mono(size: 11, color: Press.inkAt(0.55)),
          ),
          const SizedBox(height: 18),
          Center(
            child: Transform.rotate(
              angle: -4 * math.pi / 180,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: _maxHeight),
                child: Image.memory(controller.sticker!, fit: BoxFit.contain),
              ),
            ),
          ),
        ],
      ),
      StickerStatus.error => ServerResponse(
        body: controller.stickerError ?? '',
        at: null,
      ),
    };
    if (body == null) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(top: 40), child: body);
  }
}
```

In `lib/features/cover/cover_page.dart`, build `StickerSheet(controller:
controller)` beside the other three sections. On a wide screen it fills the
space under the plate specs:

```dart
                                  // The sticker fills the space under the specs.
                                  Expanded(
                                    flex: 4,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [specs, sticker],
                                    ),
                                  ),
```

On a narrow screen it goes between the specs and the actions.

## 6. The tests

`test/sticker_service_test.dart` checks the request asks for a transparent
background and sends the cover as base64, and that the reader returns the image,
skips draft images and reports blocked or empty responses.

`test/cover_controller_sticker_test.dart` checks the states: a sticker from the
current cover, a failure that keeps the cover, no call before a cover exists,
one call per double click, and stale stickers dropped.

The tests cannot judge the sticker itself. Run the app for that.

## Run it

```
flutter pub get
flutter run -d chrome
```

| Do this | What you should see |
| --- | --- |
| Make a cover | The cover prints as in step 5, and *Make a sticker* turns on. |
| Press *Make a sticker* | The button reads *Cutting the sticker…*, and the same words appear in blue under the plate specs. |
| Wait about 30 seconds | The act appears under the specs in a glitter foil frame, with the grid showing around it. |
| Make another cover | The old sticker disappears. |

---

## You are done

One more call, one new field. The cover goes back to Nano Banana 3 and comes
out as a sticker.

## Steps

| Step | Branch | Adds |
| --- | --- | --- |
| 0 | `00_starter` | the static sheet |
| 1 | `01_state` | state and a stub service |
| 2 | `02_photo` | the photo: picker, camera, download |
| 3 | `03_model` | the model: Firebase AI Logic and Gemini |
| 4 | `04_sheet` | the sheet: responsive layout, press log, error panel |
| 5 | `05_design` | the look: theme, fonts, animations |
| **6** | **`06_sticker`** | **the sticker: Nano Banana 3, transparent background 📍** |

## Layout

```
lib/
  prompts/sticker_prompt.dart          what to cut out, and the foil frame
  services/sticker_service.dart        the direct Firebase AI Logic call
  features/cover/widgets/
    sticker_sheet.dart                 the sticker on the sheet
```
