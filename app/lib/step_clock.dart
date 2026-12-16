/// The sequencer's clock: which 16th steps are due, and where the playhead is,
/// from a millisecond counter the caller reads.
///
/// Steps are counted from an anchor (the moment step 0 sounded). A tempo change
/// moves the anchor so the song carries on from the beat it had reached;
/// without that, every step since Play would be re-timed at the new tempo, and
/// a nudge of the slider would fire a burst of notes or leave a long silence.
class StepClock {
  StepClock({required this.cols, double bpm = 110, this.swing = 0})
    : _bpm = bpm;

  final int cols;

  /// How far odd steps are pushed late, as a fraction of a step.
  final double swing;

  /// A late frame still plays the steps it missed, up to this old. Older ones
  /// are skipped: after a long gap (frames stop while the window is hidden)
  /// they would all sound at once.
  static const double catchUpMs = 250;

  double _bpm;
  double _anchorMs = 0;
  int _next = 0;

  double get stepMs => 60000 / _bpm / 4;

  /// Steps that have come due since [start].
  int get stepsPlayed => _next;

  void start(num nowMs) {
    _anchorMs = nowMs.toDouble();
    _next = 0;
  }

  void setBpm(double bpm, num nowMs) {
    _anchorMs = nowMs - (nowMs - _anchorMs) * _bpm / bpm;
    _bpm = bpm;
  }

  double _onsetMs(int k) => (k + (k.isOdd ? swing : 0.0)) * stepMs;

  /// The columns to sound now, in order.
  List<int> takeDue(num nowMs) {
    final elapsed = nowMs - _anchorMs;
    final due = <int>[];
    while (_onsetMs(_next) <= elapsed) {
      if (elapsed - _onsetMs(_next) <= catchUpMs) due.add(_next % cols);
      _next++;
    }
    return due;
  }

  /// How far through the bar the song is, 0..1.
  double playhead(num nowMs) {
    final barMs = cols * stepMs;
    return ((nowMs - _anchorMs) % barMs) / barMs;
  }
}
