import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/name_type.dart';
import 'package:discere/learning/model/review_mode.dart';
import 'package:discere/shared/util/logger.dart';

/// How a deck's JSON spells the learning settings it starts with — the
/// deck's own (`CreateDeck`) and a subdeck's learning mode (`CreateSubdeck`)
/// alike, so both read and write them the same way.
///
/// A setting is written as its storage value. Both models leave a `null` one
/// out (`includeIfNull: false`), so a deck that sets none carries no key for
/// it, and reads the same in an app that knows nothing of the setting.
abstract final class LearningSettingsJson {
  static final _log = Logger.forType(LearningSettingsJson);

  static LearningMode? learningModeFromJson(Object? json) => _fromStorageValue(
    json,
    'learningMode',
    LearningMode.values,
    (mode) => mode.storageValue,
  );

  static NameType? nameTypeFromJson(Object? json) => _fromStorageValue(
    json,
    'nameType',
    NameType.values,
    (type) => type.storageValue,
  );

  static ReviewMode? reviewModeFromJson(Object? json) => _fromStorageValue(
    json,
    'reviewMode',
    ReviewMode.values,
    (mode) => mode.storageValue,
  );

  static String? learningModeToJson(LearningMode? mode) => mode?.storageValue;

  static String? nameTypeToJson(NameType? type) => type?.storageValue;

  static String? reviewModeToJson(ReviewMode? mode) => mode?.storageValue;

  /// The one of [values] whose storage value [json] is, or `null`. A value
  /// only a newer app knows, or one of the wrong type, reads as a deck that
  /// sets none, rather than as no deck at all.
  static T? _fromStorageValue<T>(
    Object? json,
    String key,
    List<T> values,
    String Function(T value) storageValueOf,
  ) {
    if (json == null) return null;
    for (final value in values) {
      if (storageValueOf(value) == json) return value;
    }
    _log.warn('Ignoring the unknown $key "$json"');
    return null;
  }
}
