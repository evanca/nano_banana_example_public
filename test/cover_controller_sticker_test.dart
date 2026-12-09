import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nano_banana_example/services/nano_banana_service.dart';
import 'package:nano_banana_example/services/sticker_service.dart';
import 'package:nano_banana_example/state/cover_controller.dart';

final _selfie = Uint8List.fromList(const [1]);
final _firstCover = Uint8List.fromList(const [10]);
final _secondCover = Uint8List.fromList(const [20]);
final _stickerBytes = Uint8List.fromList(const [30]);

/// Prints the given covers in order, one per press.
class _FakeCovers implements NanoBananaService {
  _FakeCovers(this._covers);

  final List<Uint8List> _covers;
  int _presses = 0;

  @override
  Future<CoverDraft> generateCover({
    required Uint8List selfie,
    required String prompt,
    String mimeType = 'image/jpeg',
  }) async => CoverDraft(
    image: _covers[_presses++],
    rawText: '',
    meta: null,
    pixelSize: null,
  );
}

/// Records each paid sticker call; answers now or when the test says so.
class _FakeStickers implements StickerService {
  final List<Uint8List> covers = [];
  Completer<Uint8List>? hold;
  Exception? failure;

  @override
  Future<Uint8List> makeSticker(Uint8List cover) async {
    covers.add(cover);
    if (hold case final hold?) return hold.future;
    if (failure case final failure?) throw failure;
    return _stickerBytes;
  }
}

void main() {
  late _FakeStickers stickers;
  late CoverController controller;

  Future<void> printCover() async {
    controller.setSelfie(_selfie);
    await controller.generate();
  }

  setUp(() {
    stickers = _FakeStickers();
    controller = CoverController(
      service: _FakeCovers([_firstCover, _secondCover]),
      stickers: stickers,
    );
  });

  tearDown(() => controller.dispose());

  test('cuts the sticker from the cover on the sheet', () async {
    await printCover();

    await controller.makeSticker();

    expect(stickers.covers, [_firstCover]);
    expect(controller.stickerStatus, StickerStatus.ready);
    expect(controller.sticker, _stickerBytes);
  });

  test('shows the failure and keeps the cover when the cut fails', () async {
    stickers.failure = const NanoBananaException(
      'The sticker request failed (400).',
    );
    await printCover();

    await controller.makeSticker();

    expect(controller.stickerStatus, StickerStatus.error);
    expect(controller.stickerError, contains('failed (400)'));
    expect(controller.sticker, isNull);
    expect(controller.draft?.image, _firstCover);
    expect(controller.canMakeSticker, isTrue);
  });

  test('makes no paid call before a cover exists', () async {
    await controller.makeSticker();

    expect(stickers.covers, isEmpty);
    expect(controller.stickerStatus, StickerStatus.idle);
  });

  test('sends one request however often the button is pressed', () async {
    stickers.hold = Completer();
    await printCover();

    final first = controller.makeSticker();
    final second = controller.makeSticker();
    expect(controller.stickerStatus, StickerStatus.cutting);
    expect(controller.canMakeSticker, isFalse);

    stickers.hold!.complete(_stickerBytes);
    await Future.wait([first, second]);
    expect(stickers.covers, hasLength(1));
  });

  test('a new cover drops the old sticker', () async {
    await printCover();
    await controller.makeSticker();

    await controller.generate();

    expect(controller.sticker, isNull);
    expect(controller.stickerStatus, StickerStatus.idle);
    expect(controller.draft?.image, _secondCover);
  });

  test('drops a sticker that arrives after a new cover started', () async {
    stickers.hold = Completer();
    await printCover();
    final cutting = controller.makeSticker();

    await controller.generate();
    stickers.hold!.complete(_stickerBytes);
    await cutting;

    expect(controller.sticker, isNull);
    expect(controller.stickerStatus, StickerStatus.idle);
  });
}
