/// The cat's emotion table: 60 named emotions, each tied to one pre-rendered
/// clip (see assets/cat/manifest.json) plus a few playback modifiers.
///
/// There is no clip per emotion. Emotions are composed from the 11 body clips
/// and cheap Flutter-side modifiers ([CatFx], playback [rate], [hold], which
/// perch, whether the cat turns its back), so a new mood costs a row, not a
/// render. The weights are the emotion's centre in the mood space
/// (affection, energy, curiosity, annoyance, trust), each in -1..1.
library;

/// The mood axes, in the order used by [CatEmotion.weights].
enum CatAxis { affection, energy, curiosity, annoyance, trust }

enum CatGroup { calm, happy, curious, wary, annoyed, needy, idle }

/// A cheap draw-time modifier layered on the clip.
enum CatFx {
  none,

  /// Head tilt: a small rotation, for confusion and begging.
  tilt,

  /// Fur puff: the sprite swells a little for a beat.
  puff,

  /// A hop: a short vertical bounce (zoomies, pounce).
  hop,

  /// A slow vertical sway (yawn, kneading, headbutt).
  bob,
}

/// Where the cat likes to be when it feels this. The actor falls back to any
/// perch that fits when the preferred one does not.
enum CatPerchKind { balance, top, tile, upNext, dock }

class CatEmotion {
  const CatEmotion(
    this.id,
    this.name,
    this.group,
    this.weights,
    this.clip, {
    this.perch,
    this.away = false,
    this.fx = CatFx.none,
    this.rate = 1,
    this.hold = 6,
    this.walks = false,
  });

  final int id;
  final String name;
  final CatGroup group;

  /// Centre in mood space: affection, energy, curiosity, annoyance, trust.
  final List<double> weights;

  /// The body clip that plays: one of the names in the manifest.
  final String clip;
  final CatPerchKind? perch;

  /// The cat turns its back to the user while this plays (the refusal look).
  final bool away;
  final CatFx fx;

  /// Playback speed multiplier for the clip.
  final double rate;

  /// Seconds the pose is held (the breathing loop runs, then it freezes).
  final double hold;

  /// The emotion is expressed while moving, so the actor walks a loop.
  final bool walks;
}

CatEmotion _e(
  String name,
  CatGroup g,
  List<double> w,
  String clip, {
  CatPerchKind? perch,
  bool away = false,
  CatFx fx = CatFx.none,
  double rate = 1,
  double hold = 6,
  bool walks = false,
}) => CatEmotion(
  -1,
  name,
  g,
  w,
  clip,
  perch: perch,
  away: away,
  fx: fx,
  rate: rate,
  hold: hold,
  walks: walks,
);

final List<CatEmotion> kCatEmotions = _number([
  // Calm
  _e('content', CatGroup.calm, [.4, -.1, 0, -.4, .3], 'sit'),
  _e(
    'relaxed',
    CatGroup.calm,
    [.3, -.4, -.2, -.5, .4],
    'lie',
    perch: CatPerchKind.top,
    hold: 9,
  ),
  _e(
    'sleepy',
    CatGroup.calm,
    [.1, -.8, -.3, -.2, .1],
    'sit',
    fx: CatFx.bob,
    rate: .7,
  ),
  _e(
    'drowsy',
    CatGroup.calm,
    [.1, -.9, -.4, -.1, .1],
    'lie',
    perch: CatPerchKind.dock,
    hold: 10,
  ),
  _e(
    'asleep',
    CatGroup.calm,
    [0, -1, -.5, -.3, .2],
    'sleep',
    perch: CatPerchKind.dock,
    hold: 16,
  ),
  _e(
    'dreaming',
    CatGroup.calm,
    [.2, -.9, 0, -.3, .3],
    'sleep',
    perch: CatPerchKind.dock,
    hold: 14,
    rate: 1.4,
  ),
  _e(
    'loafing',
    CatGroup.calm,
    [.2, -.5, -.3, -.3, .3],
    'lie',
    perch: CatPerchKind.top,
    hold: 12,
  ),
  _e('serene', CatGroup.calm, [.3, -.2, -.2, -.6, .5], 'sit', hold: 9),
  // Happy
  _e(
    'purring',
    CatGroup.happy,
    [.9, -.3, 0, -.6, .7],
    'lie',
    perch: CatPerchKind.top,
    fx: CatFx.bob,
    hold: 10,
  ),
  _e(
    'delighted',
    CatGroup.happy,
    [.8, .4, .3, -.7, .5],
    'sit',
    perch: CatPerchKind.balance,
    fx: CatFx.hop,
    rate: 1.2,
  ),
  _e(
    'playful',
    CatGroup.happy,
    [.5, .8, .6, -.4, .3],
    'walk',
    fx: CatFx.hop,
    rate: 1.3,
    walks: true,
  ),
  _e(
    'zoomies',
    CatGroup.happy,
    [.2, 1, .5, -.2, 0],
    'walk',
    perch: CatPerchKind.dock,
    fx: CatFx.hop,
    rate: 1.9,
    walks: true,
  ),
  _e(
    'proud',
    CatGroup.happy,
    [.5, .4, 0, -.5, .5],
    'walk',
    perch: CatPerchKind.top,
    rate: .9,
    walks: true,
  ),
  _e('smug', CatGroup.happy, [.4, -.1, -.1, -.2, .2], 'tail_flick'),
  _e(
    'cuddly',
    CatGroup.happy,
    [1, -.2, 0, -.6, .8],
    'lie',
    perch: CatPerchKind.balance,
    fx: CatFx.bob,
    hold: 10,
  ),
  _e(
    'grateful',
    CatGroup.happy,
    [.8, 0, 0, -.5, .8],
    'sit',
    perch: CatPerchKind.balance,
    rate: .8,
    hold: 8,
  ),
  // Curious
  _e(
    'alert',
    CatGroup.curious,
    [.1, .5, .7, -.1, 0],
    'sit',
    fx: CatFx.puff,
    rate: 1.2,
    hold: 4,
  ),
  _e(
    'intrigued',
    CatGroup.curious,
    [.2, .3, .9, -.2, .2],
    'sit',
    perch: CatPerchKind.balance,
    fx: CatFx.tilt,
  ),
  _e(
    'stalking',
    CatGroup.curious,
    [-.1, .7, .8, 0, -.1],
    'walk',
    perch: CatPerchKind.upNext,
    rate: .55,
    walks: true,
  ),
  _e(
    'pouncing',
    CatGroup.curious,
    [0, 1, .8, .1, 0],
    'startled',
    fx: CatFx.hop,
    rate: 1.5,
    hold: 2,
  ),
  _e(
    'investigating',
    CatGroup.curious,
    [.1, .4, 1, -.1, .1],
    'walk',
    perch: CatPerchKind.upNext,
    rate: .8,
    walks: true,
  ),
  _e('confused', CatGroup.curious, [0, 0, .6, .2, -.2], 'sit', fx: CatFx.tilt),
  _e('startled', CatGroup.curious, [0, .6, .2, .3, -.4], 'startled', hold: 2),
  _e(
    'surprised',
    CatGroup.curious,
    [.1, .5, .4, 0, -.1],
    'startled',
    rate: .8,
    hold: 2,
  ),
  // Wary
  _e('wary', CatGroup.wary, [-.2, .2, .3, .3, -.6], 'sit', away: true),
  _e(
    'nervous',
    CatGroup.wary,
    [-.2, .4, .2, .3, -.7],
    'walk',
    rate: 1.3,
    walks: true,
  ),
  _e(
    'suspicious',
    CatGroup.wary,
    [-.3, 0, .4, .4, -.8],
    'tail_flick',
    away: true,
  ),
  _e(
    'hiding',
    CatGroup.wary,
    [-.3, -.2, 0, .2, -.9],
    'turn_away',
    perch: CatPerchKind.dock,
    away: true,
    hold: 12,
  ),
  _e(
    'flattened-ears',
    CatGroup.wary,
    [-.4, .2, 0, .6, -.7],
    'sit',
    fx: CatFx.puff,
  ),
  _e(
    'puffed',
    CatGroup.wary,
    [-.4, .7, 0, .6, -.8],
    'startled',
    fx: CatFx.puff,
    hold: 3,
  ),
  _e(
    'scared',
    CatGroup.wary,
    [-.5, .5, .1, .3, -1],
    'startled',
    perch: CatPerchKind.dock,
    rate: 1.3,
    hold: 3,
  ),
  _e(
    'worried',
    CatGroup.wary,
    [-.1, 0, .2, .1, -.5],
    'sit',
    away: true,
    rate: .9,
  ),
  // Annoyed
  _e(
    'grumpy',
    CatGroup.annoyed,
    [-.4, 0, -.2, .7, -.2],
    'tail_flick',
    away: true,
  ),
  _e(
    'irritated',
    CatGroup.annoyed,
    [-.5, .3, -.1, .8, -.3],
    'tail_flick',
    rate: 1.4,
  ),
  _e(
    'sulking',
    CatGroup.annoyed,
    [-.5, -.3, -.3, .6, -.4],
    'turn_away',
    perch: CatPerchKind.dock,
    away: true,
    hold: 12,
  ),
  _e(
    'aloof',
    CatGroup.annoyed,
    [-.3, 0, -.3, .4, -.1],
    'turn_away',
    away: true,
  ),
  _e('ignoring', CatGroup.annoyed, [-.4, 0, -.4, .5, -.2], 'groom', away: true),
  _e(
    'offended',
    CatGroup.annoyed,
    [-.6, .1, -.2, .7, -.5],
    'turn_away',
    away: true,
    hold: 9,
  ),
  _e(
    'hissing',
    CatGroup.annoyed,
    [-.8, .6, 0, 1, -.8],
    'startled',
    fx: CatFx.puff,
    rate: 1.2,
    hold: 3,
  ),
  _e(
    'tail-lashing',
    CatGroup.annoyed,
    [-.5, .5, 0, .8, -.3],
    'tail_flick',
    rate: 1.6,
  ),
  // Needy
  _e(
    'lonely',
    CatGroup.needy,
    [.5, -.3, 0, -.1, .3],
    'lie',
    perch: CatPerchKind.dock,
    hold: 10,
  ),
  _e(
    'bored',
    CatGroup.needy,
    [0, -.4, .1, .2, 0],
    'lie',
    perch: CatPerchKind.dock,
    rate: .8,
  ),
  _e(
    'hungry',
    CatGroup.needy,
    [.3, .2, .2, .1, .1],
    'walk',
    perch: CatPerchKind.balance,
    walks: true,
  ),
  _e(
    'begging',
    CatGroup.needy,
    [.6, .2, 0, -.2, .4],
    'sit',
    perch: CatPerchKind.balance,
    fx: CatFx.tilt,
    hold: 8,
  ),
  _e(
    'clingy',
    CatGroup.needy,
    [.9, .3, 0, -.3, .6],
    'sit',
    perch: CatPerchKind.balance,
    fx: CatFx.bob,
    hold: 8,
  ),
  _e(
    'sad',
    CatGroup.needy,
    [.2, -.5, -.2, .1, 0],
    'lie',
    perch: CatPerchKind.dock,
    rate: .7,
    hold: 10,
  ),
  _e(
    'missing-you',
    CatGroup.needy,
    [.7, -.3, 0, 0, .4],
    'sit',
    perch: CatPerchKind.balance,
    rate: .8,
    hold: 9,
  ),
  _e(
    'neglected',
    CatGroup.needy,
    [.1, -.4, -.2, .3, -.2],
    'lie',
    perch: CatPerchKind.dock,
    rate: .7,
    hold: 9,
  ),
  // Idle
  _e('grooming', CatGroup.idle, [.1, -.1, 0, -.3, .3], 'groom', hold: 8),
  _e(
    'stretching',
    CatGroup.idle,
    [.2, .1, 0, -.4, .3],
    'stretch',
    perch: CatPerchKind.dock,
  ),
  _e(
    'yawning',
    CatGroup.idle,
    [0, -.6, -.2, -.2, .1],
    'stretch',
    fx: CatFx.bob,
    rate: .6,
  ),
  _e(
    'kneading',
    CatGroup.idle,
    [.8, -.2, 0, -.5, .7],
    'lie',
    perch: CatPerchKind.top,
    fx: CatFx.bob,
    rate: 1.2,
    hold: 9,
  ),
  _e(
    'head-butt',
    CatGroup.idle,
    [.9, .3, 0, -.6, .8],
    'sit',
    perch: CatPerchKind.balance,
    fx: CatFx.bob,
    rate: 1.3,
  ),
  _e('slow-blink', CatGroup.idle, [.6, -.3, -.1, -.5, .8], 'sit', rate: .6),
  _e('tail-flick', CatGroup.idle, [0, 0, .2, .1, 0], 'tail_flick'),
  _e('staring-at-nothing', CatGroup.idle, [0, -.1, .5, 0, 0], 'sit', hold: 9),
  _e(
    'chasing-tail',
    CatGroup.idle,
    [.2, .8, .4, 0, .2],
    'turn',
    fx: CatFx.hop,
    rate: 1.6,
    hold: 3,
  ),
  _e(
    'falling-off',
    CatGroup.idle,
    [0, .3, 0, .3, -.2],
    'startled',
    fx: CatFx.hop,
    rate: 1.1,
    hold: 2,
  ),
  _e(
    'loaf-flip',
    CatGroup.idle,
    [.4, .1, .1, -.3, .3],
    'lie',
    perch: CatPerchKind.top,
    fx: CatFx.tilt,
  ),
  _e(
    'sneezing',
    CatGroup.idle,
    [0, 0, 0, .1, 0],
    'startled',
    rate: .7,
    hold: 2,
  ),
  // Moods that read as a lick rather than a wash.
  _e('tidying-up', CatGroup.calm, [.2, -.2, -.1, -.3, .4], 'lick', hold: 8),
  _e(
    'self-care',
    CatGroup.happy,
    [.4, -.2, 0, -.5, .5],
    'lick',
    perch: CatPerchKind.top,
    hold: 8,
  ),
]);

List<CatEmotion> _number(List<CatEmotion> rows) => [
  for (var i = 0; i < rows.length; i++)
    CatEmotion(
      i,
      rows[i].name,
      rows[i].group,
      rows[i].weights,
      rows[i].clip,
      perch: rows[i].perch,
      away: rows[i].away,
      fx: rows[i].fx,
      rate: rows[i].rate,
      hold: rows[i].hold,
      walks: rows[i].walks,
    ),
];

CatEmotion catEmotionNamed(String name) =>
    kCatEmotions.firstWhere((e) => e.name == name);
