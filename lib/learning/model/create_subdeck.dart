import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/learning_settings_json.dart';
import 'package:json_annotation/json_annotation.dart';

part 'create_subdeck.g.dart';

/// A subdeck as a deck's JSON names it — in the catalog, in a shared file
/// or QR code: a part of the deck, such as a difficulty level, that the user
/// can switch off.
@JsonSerializable(includeIfNull: false)
class CreateSubdeck {
  /// Stable across versions of the deck: an update finds the subdeck again
  /// by it, and keeps whether the user switched it off.
  final String id;
  final String name;
  final Set<String> speciesNames;

  /// The learning mode the subdeck starts with where it differs from the
  /// deck's — written from the stored subdeck when sharing, and taken only
  /// by a subdeck created from this one: on import, and by an update that
  /// brings the subdeck new. A subdeck already stored keeps its own, as the
  /// setting is the user's. `null` for the deck's own learning mode.
  @JsonKey(
    fromJson: LearningSettingsJson.learningModeFromJson,
    toJson: LearningSettingsJson.learningModeToJson,
  )
  final LearningMode? learningMode;

  const CreateSubdeck({
    required this.id,
    required this.name,
    required this.speciesNames,
    this.learningMode,
  });

  factory CreateSubdeck.fromJson(Map<String, dynamic> json) =>
      _$CreateSubdeckFromJson(json);

  Map<String, dynamic> toJson() => _$CreateSubdeckToJson(this);

  /// This subdeck holding [speciesNames] instead — everything else, the
  /// learning mode included, stays as it is.
  CreateSubdeck withSpeciesNames(Set<String> speciesNames) => CreateSubdeck(
    id: id,
    name: name,
    speciesNames: speciesNames,
    learningMode: learningMode,
  );
}
