import 'package:flutter_test/flutter_test.dart';
import 'package:saohud_desktop/widgets/deep_eye_preview.dart';

void main() {
  test('parses overlay payload from backend', () {
    final overlay = FrameOverlay.tryParse({
      'boxes': [
        {
          'name': 'person',
          'conf': 0.91,
          'xyxy': [0.1, 0.2, 0.5, 0.9],
        },
      ],
      'pose': [
        {'id': 'nose', 'x': 0.4, 'y': 0.3},
        {'id': 'l_shoulder', 'x': 0.3, 'y': 0.5},
      ],
      'mouth': [
        {'x': 0.41, 'y': 0.35},
      ],
      'target': [0.1, 0.2, 0.5, 0.9],
      'presence': 'sitting',
    })!;

    expect(overlay.boxes.single.name, 'person');
    expect(overlay.boxes.single.conf, closeTo(0.91, 1e-9));
    expect(overlay.pose.map((p) => p.id), ['nose', 'l_shoulder']);
    expect(overlay.mouth.single.x, closeTo(0.41, 1e-9));
    expect(overlay.target, [0.1, 0.2, 0.5, 0.9]);
    expect(overlay.presence, 'sitting');
  });

  test('rejects missing overlay', () {
    expect(FrameOverlay.tryParse(null), isNull);
    expect(FrameOverlay.tryParse('nope'), isNull);
  });
}
