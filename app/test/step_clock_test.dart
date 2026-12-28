import 'package:emojio/step_clock.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [clock] at 60 fps from [from] to [to] ms; every step it played.
List<int> run(StepClock clock, double from, double to) => [
  for (var t = from; t < to; t += 1000 / 60) ...clock.takeDue(t),
];

void main() {
  test('plays the columns in order and wraps', () {
    final c = StepClock(cols: 16, bpm: 120)..start(0); // 125 ms a step
    expect(run(c, 0, 125.0 * 18), [for (var i = 0; i < 18; i++) i % 16]);
    expect(c.stepsPlayed, 18);
  });

  test('speeding up mid-song keeps its place instead of firing a burst', () {
    final c = StepClock(cols: 16, bpm: 90)..start(0);
    run(c, 0, 20000);
    final before = c.playhead(20000);
    c.setBpm(180, 20000);
    expect(c.playhead(20000), closeTo(before, 1e-9));
    expect(c.takeDue(20000).length, lessThanOrEqualTo(1));
    // One second at 180 is 12 steps.
    expect(run(c, 20000, 21000).length, closeTo(12, 1));
  });

  test('slowing down mid-song leaves no silence', () {
    final c = StepClock(cols: 16, bpm: 180)..start(0);
    run(c, 0, 20000);
    c.setBpm(60, 20000);
    // One second at 60 is 4 steps.
    expect(run(c, 20000, 21000).length, closeTo(4, 1));
  });

  test('dragging the slider through many tempos plays at a steady rate', () {
    final c = StepClock(cols: 16, bpm: 60)..start(0);
    var t = 0.0, steps = 0;
    for (var bpm = 60; bpm <= 180; bpm++, t += 1000 / 60) {
      c.setBpm(bpm.toDouble(), t);
      final due = c.takeDue(t).length;
      expect(due, lessThanOrEqualTo(1));
      steps += due;
    }
    // 121 frames, about 2 s at an average of 120 BPM (8 steps a second).
    expect(steps, closeTo(16, 2));
  });

  test('a late frame still plays what it missed', () {
    final c = StepClock(cols: 16, bpm: 120)..start(0);
    expect(c.takeDue(0), [0]);
    expect(c.takeDue(260), [1, 2]);
  });

  test('a long gap skips what was missed and stays on the beat', () {
    final c = StepClock(cols: 16, bpm: 120)..start(0);
    c.takeDue(0);
    expect(c.takeDue(60000).length, lessThanOrEqualTo(3));
    expect(c.stepsPlayed, 481);
    expect(c.takeDue(60125), [481 % 16]);
  });
}
