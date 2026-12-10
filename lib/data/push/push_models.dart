/// What the person asked to be told about, in their own words. The server holds the same settings per device and
/// renders every notice from them, so a device in [PushMode.text] never receives content.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

/// The things worth a notification.
enum PushEvent {
  /// A reply in a chat the person is waiting on.
  reply,

  /// The agent waits for an approval.
  approval,

  /// A scheduled job finished.
  job,

  /// A provider's usage window is about to run out (a pace forecast, or 95% used).
  usage,
}

/// What a notification shows besides the person's own words.
enum PushMode {
  /// The person's text as the title, a line of what happened as the body.
  content,

  /// Only the person's text; nothing about the event leaves the server for this device.
  text;

  String get wire => name;

  static PushMode? fromWire(Object? value) =>
      value is String ? PushMode.values.asNameMap()[value] : null;
}

final class PushEventSettings {
  const PushEventSettings({
    required this.on,
    required this.text,
    required this.mode,
    this.muted = const [],
  });

  static const defaultText = 'Attention!';
  static const maxText = 100;

  final bool on;
  final String text;
  final PushMode mode;

  /// Provider slugs whose usage alerts are off ([PushEvent.usage] only).
  final List<String> muted;

  /// [raw] as the server stores it: trimmed, at most [maxText] characters, never empty.
  static String cleanText(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultText;
    final cut = trimmed.runes.length > maxText
        ? String.fromCharCodes(trimmed.runes.take(maxText))
        : trimmed;
    return cut.trimRight();
  }

  PushEventSettings copyWith({
    bool? on,
    String? text,
    PushMode? mode,
    List<String>? muted,
  }) => PushEventSettings(
    on: on ?? this.on,
    text: text ?? this.text,
    mode: mode ?? this.mode,
    muted: muted ?? this.muted,
  );

  /// [withMuted] sends [muted] even when it is empty ([PushEvent.usage]): the server merges a PATCH key by key, so an
  /// absent list would keep the old one and the last provider turned back on would stay muted.
  Map<String, Object?> toJson({bool withMuted = false}) => {
    'on': on,
    'text': text,
    'mode': mode.wire,
    if (withMuted || muted.isNotEmpty) 'muted': muted,
  };

  /// [json] over [fallback]: a field that is missing or the wrong type keeps the fallback's value.
  static PushEventSettings read(Object? json, PushEventSettings fallback) {
    if (json is! Map) return fallback;
    final on = json['on'];
    final text = json['text'];
    final muted = json['muted'];
    return PushEventSettings(
      on: on is bool ? on : fallback.on,
      text: text is String ? cleanText(text) : fallback.text,
      mode: PushMode.fromWire(json['mode']) ?? fallback.mode,
      muted: muted is List
          ? [
              for (final slug in muted)
                if (slug is String && slug.isNotEmpty) slug,
            ]
          : fallback.muted,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PushEventSettings &&
      other.on == on &&
      other.text == text &&
      other.mode == mode &&
      listEquals(other.muted, muted);

  @override
  int get hashCode => Object.hash(on, text, mode, Object.hashAll(muted));
}

final class PushSettings {
  const PushSettings(this.events);

  /// The server's defaults.
  static const defaults = PushSettings({
    PushEvent.reply: PushEventSettings(
      on: true,
      text: PushEventSettings.defaultText,
      mode: PushMode.text,
    ),
    PushEvent.approval: PushEventSettings(
      on: true,
      text: PushEventSettings.defaultText,
      mode: PushMode.content,
    ),
    PushEvent.job: PushEventSettings(
      on: true,
      text: PushEventSettings.defaultText,
      mode: PushMode.content,
    ),
    PushEvent.usage: PushEventSettings(
      on: true,
      text: PushEventSettings.defaultText,
      mode: PushMode.content,
    ),
  });

  final Map<PushEvent, PushEventSettings> events;

  PushEventSettings of(PushEvent event) =>
      events[event] ?? defaults.events[event]!;

  PushSettings withEvent(PushEvent event, PushEventSettings settings) =>
      PushSettings({...events, event: settings});

  Map<String, Object?> toJson() => {
    for (final event in PushEvent.values)
      event.name: of(event).toJson(withMuted: event == PushEvent.usage),
  };

  static PushSettings fromJson(Object? json) {
    final map = json is Map ? json : const <Object?, Object?>{};
    return PushSettings({
      for (final event in PushEvent.values)
        event: PushEventSettings.read(map[event.name], defaults.of(event)),
    });
  }

  /// Reads settings stored as a JSON string, or the defaults when there is none or it is damaged.
  static PushSettings decode(String? stored) {
    if (stored == null) return defaults;
    try {
      return fromJson(jsonDecode(stored));
    } on FormatException {
      return defaults;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PushSettings &&
      PushEvent.values.every((event) => other.of(event) == of(event));

  @override
  int get hashCode => Object.hashAll(PushEvent.values.map(of));
}

/// One notification as the server rendered it for this device (the Android stream's `notice` frame). In
/// [PushMode.text] the server leaves [body] out, so nothing about the event is on the phone.
final class PushNotice {
  const PushNotice({
    required this.eventId,
    required this.kind,
    required this.sessionId,
    this.title,
    this.body,
    this.category,
    this.collapse,
  });

  final String eventId;

  /// `reply`, `approval`, `job`, `usage`, `approval_done` (withdraws an approval's notification) or `test`.
  final String kind;

  /// The stored chat id, or a scheduled run's `cron_<job id>_<date>_<time>`. Empty for `usage`, which is about no
  /// chat.
  final String sessionId;

  /// The person's own words.
  final String? title;
  final String? body;
  final String? category;

  /// Notices with the same collapse id replace one another.
  final String? collapse;

  static String? _text(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  /// Null when [json] lacks an id, a kind or (for any kind but `usage`) a session.
  static PushNotice? fromJson(Object? json) {
    if (json is! Map) return null;
    final eventId = _text(json['event_id']);
    final kind = _text(json['kind']);
    final session = kind == 'usage' ? '' : _text(json['session_id']);
    if (eventId == null || kind == null || session == null) return null;
    return PushNotice(
      eventId: eventId,
      kind: kind,
      sessionId: session,
      title: _text(json['title']),
      body: _text(json['body']),
      category: _text(json['category']),
      collapse: _text(json['collapse']),
    );
  }
}
