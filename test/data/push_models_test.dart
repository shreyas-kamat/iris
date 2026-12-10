/// The push settings and notice models: the usage alert kind.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/data/push/push_models.dart';

void main() {
  test('usage settings default on in content mode', () {
    final usage = PushSettings.defaults.of(PushEvent.usage);
    expect(usage.on, isTrue);
    expect(usage.text, PushEventSettings.defaultText);
    expect(usage.mode, PushMode.content);
    expect(usage.muted, isEmpty);
    expect(PushSettings.defaults.toJson()['usage'], {
      'on': true,
      'text': 'Attention!',
      'mode': 'content',
      'muted': <String>[],
    });
  });

  test('muted round-trips, and usage always sends it', () {
    final settings = PushSettings.defaults.withEvent(
      PushEvent.usage,
      PushSettings.defaults
          .of(PushEvent.usage)
          .copyWith(muted: ['openai-codex', 'custom:box']),
    );
    final json = settings.toJson();
    expect((json['usage']! as Map)['muted'], ['openai-codex', 'custom:box']);
    expect(PushSettings.fromJson(json), settings);
    expect(PushSettings.fromJson(json).of(PushEvent.usage).muted, [
      'openai-codex',
      'custom:box',
    ]);
    expect((json['reply']! as Map).containsKey('muted'), isFalse);

    final cleared = settings.withEvent(
      PushEvent.usage,
      settings.of(PushEvent.usage).copyWith(muted: const []),
    );
    // The server merges a PATCH key by key: an absent list would keep the old one, so the last provider turned back on
    // would stay muted.
    expect((cleared.toJson()['usage']! as Map)['muted'], isEmpty);
    expect(cleared, PushSettings.defaults);
  });

  test('a damaged muted list keeps only strings', () {
    final read = PushSettings.fromJson({
      'usage': {
        'muted': ['anthropic', 5, '', null],
      },
    });
    expect(read.of(PushEvent.usage).muted, ['anthropic']);
    expect(
      PushSettings.fromJson({
        'usage': {'muted': 'anthropic'},
      }).of(PushEvent.usage).muted,
      isEmpty,
    );
  });

  test('a usage notice without a session is kept', () {
    final notice = PushNotice.fromJson({
      'event_id': 'e1',
      'kind': 'usage',
      'session_id': '',
      'title': 'OpenAI Codex usage',
      'body': 'At this pace it runs out in about 40 min.',
      'category': null,
      'collapse': 'usage-forecast-openai-codex::Session',
    });
    expect(notice, isNotNull);
    expect(notice!.kind, 'usage');
    expect(notice.sessionId, '');
    expect(notice.collapse, 'usage-forecast-openai-codex::Session');
  });

  test('other kinds still need a session', () {
    expect(
      PushNotice.fromJson({
        'event_id': 'e1',
        'kind': 'reply',
        'session_id': '',
      }),
      isNull,
    );
  });
}
