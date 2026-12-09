import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../prompts/cover_prompt.dart';
import '../prompts/cover_styles.dart';
import '../services/cover_download.dart';
import '../services/nano_banana_service.dart';
import '../services/sticker_service.dart';

enum CoverStatus { idle, generating, ready, error }

enum StickerStatus { idle, cutting, ready, error }

/// Owns the selfie and the generated cover draft.
class CoverController extends ChangeNotifier {
  CoverController({
    ImagePicker? picker,
    NanoBananaService? service,
    StickerService? stickers,
  }) : _picker = picker ?? ImagePicker(),
       _service = service ?? NanoBananaService(),
       _stickers = stickers ?? StickerService();

  final ImagePicker _picker;
  final NanoBananaService _service;
  final StickerService _stickers;

  Uint8List? _selfie;
  Uint8List? get selfie => _selfie;

  CoverDraft? _draft;
  CoverDraft? get draft => _draft;

  /// Which art direction this draft was rolled with.
  CoverStyle? _style;
  CoverStyle? get style => _style;

  CoverStatus _status = CoverStatus.idle;
  CoverStatus get status => _status;

  String? _error;
  String? get error => _error;

  bool get hasSelfie => _selfie != null;
  bool get isBusy => _status == CoverStatus.generating;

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

  /// Stages the press log walks through.
  ///
  /// Theatre, not telemetry — the API reports no progress.
  static const List<String> pressStages = [
    'Photo received',
    'Reading the faces',
    'Cutting mask',
    'Setting the type',
    'Imposing spread',
    'Proofing',
  ];

  static const Duration _stageDuration = Duration(seconds: 2);

  /// Longest edge the selfie is scaled to before being sent.
  static const double _maxSelfieEdge = 1280;

  Timer? _pressTimer;
  int _pressStage = 0;

  /// Which stage the log is showing.
  int get pressStage => _pressStage;

  /// Stage the run halted on, or null if it has not failed.
  int? _failedStage;
  int? get failedStage => _failedStage;

  DateTime? _failedAt;
  DateTime? get failedAt => _failedAt;

  /// How many times this selfie has been sent.
  int _attempt = 0;
  int get attempt => _attempt;

  void _startPressLog() {
    _pressStage = 0;
    _pressTimer?.cancel();
    _pressTimer = Timer.periodic(_stageDuration, (timer) {
      if (_pressStage >= pressStages.length - 1) {
        timer.cancel();
        return;
      }
      _pressStage++;
      notifyListeners();
    });
  }

  void _stopPressLog() {
    _pressTimer?.cancel();
    _pressTimer = null;
  }

  @override
  void dispose() {
    _stopPressLog();
    super.dispose();
  }

  /// Opens the platform file dialog.
  Future<void> uploadSelfie() async {
    _error = null;
    notifyListeners();
    try {
      // firebase_ai base64-encodes on the main isolate, so a full-size
      // photo freezes the UI while the request is built.
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: _maxSelfieEdge,
        maxHeight: _maxSelfieEdge,
        imageQuality: 85,
      );
      if (file == null) return;
      _selfie = await file.readAsBytes();
      _draft = null;
      _status = CoverStatus.idle;
      _resetRun();
      _resetSticker();
    } on Exception catch (e) {
      _error = 'Could not read that image: $e';
      _status = CoverStatus.error;
    }
    notifyListeners();
  }

  /// Accepts bytes captured elsewhere.
  void setSelfie(Uint8List bytes) {
    _selfie = bytes;
    _draft = null;
    _error = null;
    _status = CoverStatus.idle;
    _resetRun();
    _resetSticker();
    notifyListeners();
  }

  /// A new photo starts a fresh run.
  void _resetRun() {
    _attempt = 0;
    _failedStage = null;
    _failedAt = null;
  }

  /// A sticker belongs to one cover.
  void _resetSticker() {
    _sticker = null;
    _stickerError = null;
    _stickerStatus = StickerStatus.idle;
  }

  Future<void> generate() async {
    final selfie = _selfie;
    if (selfie == null || isBusy) return;

    _status = CoverStatus.generating;
    _error = null;
    _draft = null;
    _resetSticker();
    _failedStage = null;
    _failedAt = null;
    _attempt++;
    _style = CoverStyle.random();
    debugPrint('Cover style: ${_style!.name}');
    _startPressLog();
    notifyListeners();

    try {
      _draft = await _service.generateCover(
        selfie: selfie,
        prompt: buildCoverPrompt(_style!),
      );
      _status = CoverStatus.ready;
    } on Exception catch (e) {
      _error = '$e';
      _status = CoverStatus.error;
      _failedStage = _pressStage;
      _failedAt = DateTime.now().toUtc();
    } finally {
      _stopPressLog();
    }
    notifyListeners();
  }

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

  /// Hands the artwork to the browser's download dialog.
  ///
  /// The bytes only live in memory — generating again discards them.
  Future<void> saveCover() async {
    final bytes = _draft?.image;
    if (bytes == null) return;

    final slug = (_style?.name ?? 'cover')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    try {
      await downloadCover(bytes, 'cd-cover-$slug.png');
    } on Object catch (e) {
      _error = 'Could not save the cover: $e';
      notifyListeners();
    }
  }

  void clear() {
    _selfie = null;
    _draft = null;
    _style = null;
    _error = null;
    _status = CoverStatus.idle;
    _resetSticker();
    notifyListeners();
  }
}
