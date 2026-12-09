import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

MouseCursor canvasGrabbingCursor(BuildContext context) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
    return SystemMouseCursors.grabbing;
  }
  return _WindowsPanCursor(
    (24 * MediaQuery.devicePixelRatioOf(context)).round(),
  );
}

// Flutter's Windows engine falls back to the arrow for grabbing.
// Its custom cursor channel displays the bitmap as a native cursor.
class _WindowsPanCursor extends MouseCursor {
  const _WindowsPanCursor(this.size);

  final int size;

  @override
  String get debugDescription => 'canvasGrabbing';

  String get name => 'task_schedule.$debugDescription.$size';

  @override
  MouseCursorSession createSession(int device) =>
      _PanCursorSession(this, device);

  @override
  bool operator ==(Object other) =>
      other is _WindowsPanCursor && size == other.size;

  @override
  int get hashCode => size.hashCode;
}

class _PanCursorSession extends MouseCursorSession {
  _PanCursorSession(_WindowsPanCursor super.cursor, super.device);

  static final _registered = <String, Future<void>>{};
  bool _disposed = false;

  @override
  Future<void> activate() async {
    final hand = cursor as _WindowsPanCursor;
    try {
      await _registered.putIfAbsent(hand.name, () => _register(hand));
      if (!_disposed) {
        await SystemChannels.mouseCursor.invokeMethod<void>(
          'setCustomCursor/windows',
          <String, Object>{'name': hand.name},
        );
      }
      return;
    } on MissingPluginException {
      _registered.remove(hand.name);
    } on PlatformException {
      _registered.remove(hand.name);
    }
    if (!_disposed) {
      await SystemChannels.mouseCursor.invokeMethod<void>(
        'activateSystemCursor',
        <String, Object>{'device': device, 'kind': 'click'},
      );
    }
  }

  @override
  void dispose() => _disposed = true;

  static Future<void> _register(_WindowsPanCursor hand) {
    const designSize = 24;
    final size = hand.size;
    final buffer = Uint8List(size * size * 4);
    for (var y = 0; y < size; y++) {
      final row = _closedHand[y * designSize ~/ size];
      for (var x = 0; x < size; x++) {
        final column = x * designSize ~/ size;
        if (column >= row.length || row[column] == '.') {
          continue;
        }
        final color = row[column] == '#' ? 0x24 : 0xFF;
        final offset = (y * size + x) * 4;
        buffer[offset] = color;
        buffer[offset + 1] = color;
        buffer[offset + 2] = color;
        buffer[offset + 3] = 0xFF;
      }
    }
    final hotspot = (12 * size / designSize).roundToDouble();
    return SystemChannels.mouseCursor.invokeMethod<void>(
      'createCustomCursor/windows',
      <String, Object>{
        'name': hand.name,
        'buffer': buffer,
        'hotX': hotspot,
        'hotY': hotspot,
        'width': size,
        'height': size,
      },
    );
  }
}

// 24px cursor design with a palm hotspot. Dots are transparent,
// hashes are the outline and plus signs are the fill. Trailing dots are implicit.
const _closedHand = <String>[
  '',
  '',
  '',
  '',
  '.........###',
  '......###++####',
  '.....#++#++#++###',
  '.....#++#++#++#++#',
  '.....#++#++#++#++#',
  '...###+++++++++++#',
  '..#+++##+++++++++#',
  '..#+++++#++++++++#',
  '..#++++++#+++++++#',
  '...#+++++++++++++#',
  '....#+++++++++++##',
  '.....#++++++++++#',
  '......#++++++++#',
  '.......#+++++++#',
  '.......#+++++++#',
  '.......#+++++++#',
  '.......#########',
  '',
  '',
  '',
];
