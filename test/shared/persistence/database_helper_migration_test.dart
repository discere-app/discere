import 'dart:convert';

import 'package:discere/shared/persistence/user_db_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/in_memory_user_database.dart';
import '../../support/schema_snapshot.dart';

/// Pre-v6 schema, as it existed in production before the learning_mode
/// column/composite-key migration was introduced.
const _legacyDecksSql = '''
CREATE TABLE decks (
  id              TEXT PRIMARY KEY,
  name            TEXT NOT NULL,
  description     TEXT,
  coverImagePath  TEXT,
  language        INTEGER NOT NULL DEFAULT 1
)
''';

const _legacyDeckConfigSql = '''
CREATE TABLE IF NOT EXISTS deck_config (
  deck_id              TEXT PRIMARY KEY REFERENCES decks(id) ON DELETE CASCADE,
  desired_retention    REAL    DEFAULT 0.9,
  maximum_interval     INTEGER DEFAULT 36500,
  learning_steps       TEXT    DEFAULT '1,10',
  relearning_steps     TEXT    DEFAULT '10',
  new_cards_per_day    INTEGER DEFAULT 20,
  max_reviews_per_day  INTEGER DEFAULT 200
)
''';

const _legacyFlashcardStatsSql = '''
CREATE TABLE flashcard_stats (
  species_id       TEXT NOT NULL,
  deck_id          TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
  next_review_date INTEGER,
  stability        REAL    DEFAULT 0.0,
  difficulty       REAL    DEFAULT 0.0,
  last_review_date INTEGER,
  card_state       INTEGER DEFAULT 0,
  step_index       INTEGER DEFAULT 0,
  PRIMARY KEY (deck_id, species_id)
)
''';

const _legacyDailyCountsSql = '''
CREATE TABLE IF NOT EXISTS daily_counts (
  deck_id      TEXT    NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
  date         TEXT    NOT NULL,
  new_count    INTEGER DEFAULT 0,
  review_count INTEGER DEFAULT 0,
  PRIMARY KEY (deck_id, date)
)
''';

/// v6 schema, as it existed before the review_mode column (multiple-choice
/// review) was introduced.
const _v6DeckConfigSql = '''
CREATE TABLE IF NOT EXISTS deck_config (
  deck_id              TEXT PRIMARY KEY REFERENCES decks(id) ON DELETE CASCADE,
  desired_retention    REAL    DEFAULT 0.9,
  maximum_interval     INTEGER DEFAULT 36500,
  learning_steps       TEXT    DEFAULT '1,10',
  relearning_steps     TEXT    DEFAULT '10',
  new_cards_per_day    INTEGER DEFAULT 20,
  max_reviews_per_day  INTEGER DEFAULT 200,
  learning_mode        TEXT    NOT NULL DEFAULT 'species'
)
''';

/// v8 schema, as it existed before the name_type column/composite-key
/// migration was introduced.
const _v8DeckConfigSql = '''
CREATE TABLE IF NOT EXISTS deck_config (
  deck_id              TEXT PRIMARY KEY REFERENCES decks(id) ON DELETE CASCADE,
  desired_retention    REAL    DEFAULT 0.9,
  maximum_interval     INTEGER DEFAULT 36500,
  learning_steps       TEXT    DEFAULT '1,10',
  relearning_steps     TEXT    DEFAULT '10',
  new_cards_per_day    INTEGER DEFAULT 20,
  max_reviews_per_day  INTEGER DEFAULT 200,
  learning_mode        TEXT    NOT NULL DEFAULT 'species',
  review_mode          TEXT    NOT NULL DEFAULT 'flip'
)
''';

const _v8FlashcardStatsSql = '''
CREATE TABLE flashcard_stats (
  species_id       TEXT NOT NULL,
  deck_id          TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
  learning_mode    TEXT NOT NULL DEFAULT 'species',
  next_review_date INTEGER,
  stability        REAL    DEFAULT 0.0,
  difficulty       REAL    DEFAULT 0.0,
  last_review_date INTEGER,
  card_state       INTEGER DEFAULT 0,
  step_index       INTEGER DEFAULT 0,
  PRIMARY KEY (deck_id, species_id, learning_mode)
)
''';

const _v8DailyCountsSql = '''
CREATE TABLE IF NOT EXISTS daily_counts (
  deck_id      TEXT    NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
  date         TEXT    NOT NULL,
  learning_mode TEXT   NOT NULL DEFAULT 'species',
  new_count    INTEGER DEFAULT 0,
  review_count INTEGER DEFAULT 0,
  PRIMARY KEY (deck_id, date, learning_mode)
)
''';

/// v10 schema, as it existed before the daily new-card/review limits
/// (new_cards_per_day, max_reviews_per_day, daily_counts) were removed.
const _v10DeckConfigSql = '''
CREATE TABLE IF NOT EXISTS deck_config (
  deck_id              TEXT PRIMARY KEY REFERENCES decks(id) ON DELETE CASCADE,
  desired_retention    REAL    DEFAULT 0.9,
  maximum_interval     INTEGER DEFAULT 36500,
  learning_steps       TEXT    DEFAULT '1,10',
  relearning_steps     TEXT    DEFAULT '10',
  new_cards_per_day    INTEGER DEFAULT 20,
  max_reviews_per_day  INTEGER DEFAULT 200,
  learning_mode        TEXT    NOT NULL DEFAULT 'species',
  name_type            TEXT    NOT NULL DEFAULT 'commonName',
  review_mode          TEXT    NOT NULL DEFAULT 'flip'
)
''';

/// Current (post-v11) schema, unchanged by v13 — v13 only prunes rows, it
/// doesn't alter these tables.
const _currentDeckConfigSql = '''
CREATE TABLE IF NOT EXISTS deck_config (
  deck_id              TEXT PRIMARY KEY REFERENCES decks(id) ON DELETE CASCADE,
  desired_retention    REAL    DEFAULT 0.9,
  maximum_interval     INTEGER DEFAULT 36500,
  learning_steps       TEXT    DEFAULT '1,10',
  relearning_steps     TEXT    DEFAULT '10',
  learning_mode        TEXT    NOT NULL DEFAULT 'species',
  name_type            TEXT    NOT NULL DEFAULT 'commonName',
  review_mode          TEXT    NOT NULL DEFAULT 'flip'
)
''';

const _currentFlashcardStatsSql = '''
CREATE TABLE IF NOT EXISTS flashcard_stats (
  species_id       TEXT NOT NULL,
  deck_id          TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
  learning_mode    TEXT NOT NULL DEFAULT 'species',
  name_type        TEXT NOT NULL DEFAULT 'commonName',
  next_review_date INTEGER,
  stability        REAL    DEFAULT 0.0,
  difficulty       REAL    DEFAULT 0.0,
  last_review_date INTEGER,
  card_state       INTEGER DEFAULT 0,
  step_index       INTEGER DEFAULT 0,
  PRIMARY KEY (deck_id, species_id, learning_mode, name_type)
)
''';

const _v10DailyCountsSql = '''
CREATE TABLE IF NOT EXISTS daily_counts (
  deck_id      TEXT    NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
  date         TEXT    NOT NULL,
  learning_mode TEXT   NOT NULL DEFAULT 'species',
  name_type    TEXT    NOT NULL DEFAULT 'commonName',
  new_count    INTEGER DEFAULT 0,
  review_count INTEGER DEFAULT 0,
  PRIMARY KEY (deck_id, date, learning_mode, name_type)
)
''';

/// v11 schema, as it existed before the producer-consumer enrichment rewrite
/// introduced the species-capability-queue/deck-membership/unresolved-names
/// tables and the wants_inat_photos/wants_common_names consent columns.
const _v11EnrichmentJobsSql = '''
CREATE TABLE IF NOT EXISTS enrichment_jobs (
  deck_id             TEXT PRIMARY KEY,
  status              TEXT NOT NULL,
  attempted_at        INTEGER,
  completed_at        INTEGER,
  current_stage       TEXT,
  payload_json        TEXT NOT NULL,
  failure_kind        TEXT,
  last_error          TEXT,
  progress_completed  INTEGER NOT NULL DEFAULT 0,
  progress_total      INTEGER NOT NULL DEFAULT 0,
  retry_count         INTEGER NOT NULL DEFAULT 0,
  next_attempt_at     INTEGER,
  lease_owner         TEXT,
  lease_expires_at    INTEGER,
  updated_at          INTEGER NOT NULL
)
''';

const _v11EnrichmentSpeciesWorkSql = '''
CREATE TABLE IF NOT EXISTS enrichment_species_work (
  species_id                  TEXT PRIMARY KEY,
  owner_deck_id               TEXT NOT NULL,
  deck_ids_json               TEXT NOT NULL,
  deck_count                  INTEGER NOT NULL DEFAULT 0,
  base_state                  TEXT NOT NULL DEFAULT 'pending',
  inat_primary_state          TEXT NOT NULL DEFAULT 'pending',
  species_common_names_state  TEXT NOT NULL DEFAULT 'pending',
  inat_backfill_state         TEXT NOT NULL DEFAULT 'pending',
  updated_at                  INTEGER NOT NULL
)
''';

/// True v11 taxonomy shape — before step 1 adds the retry columns and before
/// the later steps drop owner_deck_id/deck_ids_json/species_ids_json/rank/
/// scientific_name.
const _v11EnrichmentTaxonomyWorkSql = '''
CREATE TABLE IF NOT EXISTS enrichment_taxonomy_work (
  work_key             TEXT PRIMARY KEY,
  runtime_entity_key   TEXT NOT NULL UNIQUE,
  owner_deck_id        TEXT NOT NULL,
  deck_ids_json        TEXT NOT NULL,
  species_ids_json     TEXT NOT NULL,
  rank                 TEXT NOT NULL,
  scientific_name      TEXT NOT NULL,
  common_names_state   TEXT NOT NULL DEFAULT 'pending',
  updated_at           INTEGER NOT NULL
)
''';

const _v12EnrichmentSpeciesWorkSql = '''
CREATE TABLE IF NOT EXISTS enrichment_species_work (
  species_id                  TEXT PRIMARY KEY,
  owner_deck_id               TEXT NOT NULL,
  deck_ids_json               TEXT NOT NULL,
  deck_count                  INTEGER NOT NULL DEFAULT 0,
  base_state                  TEXT NOT NULL DEFAULT 'pending',
  inat_primary_state          TEXT NOT NULL DEFAULT 'pending',
  species_common_names_state  TEXT NOT NULL DEFAULT 'pending',
  inat_backfill_state         TEXT NOT NULL DEFAULT 'pending',
  wants_inat_photos           INTEGER NOT NULL DEFAULT 0,
  wants_common_names          INTEGER NOT NULL DEFAULT 0,
  updated_at                  INTEGER NOT NULL
)
''';

/// Already-shrunk (v13) shape — used to verify the v12 -> v13 migration is a
/// harmless no-op when a fresh/very-old install jumps straight to v13 with
/// nothing left to rename-recreate-copy.
const _v13EnrichmentSpeciesWorkSql = '''
CREATE TABLE IF NOT EXISTS enrichment_species_work (
  species_id          TEXT PRIMARY KEY,
  owner_deck_id       TEXT NOT NULL,
  deck_count          INTEGER NOT NULL DEFAULT 0,
  wants_inat_photos   INTEGER NOT NULL DEFAULT 0,
  wants_common_names  INTEGER NOT NULL DEFAULT 0,
  updated_at          INTEGER NOT NULL
)
''';

const _v12EnrichmentJobStagesSql = '''
CREATE TABLE IF NOT EXISTS enrichment_job_stages (
  deck_id TEXT NOT NULL,
  stage   TEXT NOT NULL,
  state   TEXT NOT NULL,
  PRIMARY KEY (deck_id, stage)
)
''';

/// Pre-v14 shape, with the `owner_deck_id` column later dropped since
/// nothing ever reads it for claiming work.
const _v13EnrichmentTaxonomyWorkSql = '''
CREATE TABLE IF NOT EXISTS enrichment_taxonomy_work (
  work_key             TEXT PRIMARY KEY,
  runtime_entity_key   TEXT NOT NULL UNIQUE,
  owner_deck_id        TEXT NOT NULL,
  deck_ids_json        TEXT NOT NULL,
  species_ids_json     TEXT NOT NULL,
  rank                 TEXT NOT NULL,
  scientific_name      TEXT NOT NULL,
  common_names_state   TEXT NOT NULL DEFAULT 'pending',
  attempt_count        INTEGER NOT NULL DEFAULT 0,
  next_attempt_at      INTEGER,
  last_error           TEXT,
  last_failure_kind    TEXT,
  updated_at           INTEGER NOT NULL
)
''';

/// Already-shrunk (v14) shape — used to verify the v13 -> v14 migration is a
/// harmless no-op when a fresh/very-old install jumps straight to v14 with
/// nothing left to rename-recreate-copy.
const _v14EnrichmentTaxonomyWorkSql = '''
CREATE TABLE IF NOT EXISTS enrichment_taxonomy_work (
  work_key             TEXT PRIMARY KEY,
  runtime_entity_key   TEXT NOT NULL UNIQUE,
  deck_ids_json        TEXT NOT NULL,
  species_ids_json     TEXT NOT NULL,
  rank                 TEXT NOT NULL,
  scientific_name      TEXT NOT NULL,
  common_names_state   TEXT NOT NULL DEFAULT 'pending',
  updated_at           INTEGER NOT NULL
)
''';

/// Full v14 shape (after v11 -> v12 added the retry columns) — the source
/// shape the v14 -> v15 migration reads and slims.
const _v14FullEnrichmentTaxonomyWorkSql = '''
CREATE TABLE IF NOT EXISTS enrichment_taxonomy_work (
  work_key             TEXT PRIMARY KEY,
  runtime_entity_key   TEXT NOT NULL UNIQUE,
  deck_ids_json        TEXT NOT NULL,
  species_ids_json     TEXT NOT NULL,
  rank                 TEXT NOT NULL,
  scientific_name      TEXT NOT NULL,
  common_names_state   TEXT NOT NULL DEFAULT 'pending',
  attempt_count        INTEGER NOT NULL DEFAULT 0,
  next_attempt_at      INTEGER,
  last_error           TEXT,
  last_failure_kind    TEXT,
  updated_at           INTEGER NOT NULL
)
''';

/// Already-slim (v15) shape — verifies the v14 -> v15 migration is a harmless
/// no-op (just creates the junction) when nothing needs backfilling/dropping.
const _v15EnrichmentTaxonomyWorkSql = '''
CREATE TABLE IF NOT EXISTS enrichment_taxonomy_work (
  work_key             TEXT PRIMARY KEY,
  runtime_entity_key   TEXT NOT NULL UNIQUE,
  common_names_state   TEXT NOT NULL DEFAULT 'pending',
  attempt_count        INTEGER NOT NULL DEFAULT 0,
  next_attempt_at      INTEGER,
  last_error           TEXT,
  last_failure_kind    TEXT,
  updated_at           INTEGER NOT NULL
)
''';

/// Pre-v17 shape of enrichment_species_capability_state, before the
/// reference_db_version column was added.
const _v16EnrichmentSpeciesCapabilityStateSql = '''
CREATE TABLE IF NOT EXISTS enrichment_species_capability_state (
  species_id        TEXT NOT NULL,
  capability        TEXT NOT NULL,
  state             TEXT NOT NULL DEFAULT 'pending',
  priority_tier     INTEGER NOT NULL DEFAULT 0,
  attempt_count     INTEGER NOT NULL DEFAULT 0,
  next_attempt_at   INTEGER,
  last_error        TEXT,
  last_failure_kind TEXT,
  updated_at        INTEGER NOT NULL,
  PRIMARY KEY (species_id, capability)
)
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'migrating v5 -> v6 preserves existing progress as species-mode data',
    () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 5);
      addTearDown(db.close);

      await db.execute(_legacyDecksSql);
      await db.execute(_legacyDeckConfigSql);
      await db.execute(_legacyFlashcardStatsSql);
      await db.execute(_legacyDailyCountsSql);

      await db.insert('decks', {'id': 'deck-1', 'name': 'Test Deck'});
      await db.insert('deck_config', {
        'deck_id': 'deck-1',
        'desired_retention': 0.85,
      });
      await db.insert('flashcard_stats', {
        'species_id': 'species-1',
        'deck_id': 'deck-1',
        'next_review_date': 1000,
        'stability': 4.2,
        'difficulty': 3.1,
        'last_review_date': 500,
        'card_state': 2,
        'step_index': 0,
      });
      await db.insert('daily_counts', {
        'deck_id': 'deck-1',
        'date': '2026-07-14',
        'new_count': 3,
        'review_count': 7,
      });

      await migrateUserDbToV6(db);

      final deckConfigRows = await db.query('deck_config');
      expect(deckConfigRows, hasLength(1));
      expect(deckConfigRows.single['learning_mode'], 'species');
      expect(deckConfigRows.single['desired_retention'], 0.85);

      final flashcardStatRows = await db.query('flashcard_stats');
      expect(flashcardStatRows, hasLength(1));
      final stat = flashcardStatRows.single;
      expect(stat['species_id'], 'species-1');
      expect(stat['deck_id'], 'deck-1');
      expect(stat['learning_mode'], 'species');
      expect(stat['next_review_date'], 1000);
      expect(stat['stability'], 4.2);
      expect(stat['difficulty'], 3.1);
      expect(stat['last_review_date'], 500);
      expect(stat['card_state'], 2);

      final dailyCountRows = await db.query('daily_counts');
      expect(dailyCountRows, hasLength(1));
      final dailyCount = dailyCountRows.single;
      expect(dailyCount['learning_mode'], 'species');
      expect(dailyCount['new_count'], 3);
      expect(dailyCount['review_count'], 7);

      // A second flashcard_stats row for the same species can now coexist
      // under a different learning mode thanks to the composite primary key.
      await db.insert('flashcard_stats', {
        'species_id': 'species-1',
        'deck_id': 'deck-1',
        'learning_mode': 'family',
      });
      final rowsAfterFamilyInsert = await db.query(
        'flashcard_stats',
        where: 'species_id = ? AND deck_id = ?',
        whereArgs: ['species-1', 'deck-1'],
      );
      expect(rowsAfterFamilyInsert, hasLength(2));
    },
  );

  test('migrating v6 -> v7 adds review_mode with a flip default, preserving '
      'existing rows', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 6);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v6DeckConfigSql);

    await db.insert('decks', {'id': 'deck-1', 'name': 'Test Deck'});
    await db.insert('deck_config', {
      'deck_id': 'deck-1',
      'desired_retention': 0.85,
      'learning_mode': 'family',
    });

    await migrateUserDbToV7(db);

    final rows = await db.query('deck_config');
    expect(rows, hasLength(1));
    expect(rows.single['deck_id'], 'deck-1');
    expect(rows.single['desired_retention'], 0.85);
    expect(rows.single['learning_mode'], 'family');
    expect(rows.single['review_mode'], 'flip');
  });

  test(
    'migrating v7 -> v8 adds sortOrder to decks, backfilled by creation order',
    () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 7);
      addTearDown(db.close);

      await db.execute(_legacyDecksSql);
      await db.insert('decks', {'id': 'deck-1', 'name': 'First'});
      await db.insert('decks', {'id': 'deck-2', 'name': 'Second'});
      await db.insert('decks', {'id': 'deck-3', 'name': 'Third'});

      await migrateUserDbToV8(db);

      final rows = await db.query('decks', orderBy: 'sortOrder ASC');
      expect(rows.map((row) => row['id']), ['deck-1', 'deck-2', 'deck-3']);
      expect(rows.map((row) => row['sortOrder']), [1, 2, 3]);
    },
  );

  test(
    'migrating v8 -> v9 preserves existing progress as commonName-type data',
    () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 8);
      addTearDown(db.close);

      await db.execute(_legacyDecksSql);
      await db.execute(_v8DeckConfigSql);
      await db.execute(_v8FlashcardStatsSql);
      await db.execute(_v8DailyCountsSql);

      await db.insert('decks', {'id': 'deck-1', 'name': 'Test Deck'});
      await db.insert('deck_config', {
        'deck_id': 'deck-1',
        'desired_retention': 0.85,
        'learning_mode': 'genus',
      });
      await db.insert('flashcard_stats', {
        'species_id': 'species-1',
        'deck_id': 'deck-1',
        'learning_mode': 'genus',
        'next_review_date': 1000,
        'stability': 4.2,
        'difficulty': 3.1,
        'last_review_date': 500,
        'card_state': 2,
        'step_index': 0,
      });
      await db.insert('daily_counts', {
        'deck_id': 'deck-1',
        'date': '2026-07-14',
        'learning_mode': 'genus',
        'new_count': 3,
        'review_count': 7,
      });

      await migrateUserDbToV9(db);

      final deckConfigRows = await db.query('deck_config');
      expect(deckConfigRows, hasLength(1));
      expect(deckConfigRows.single['learning_mode'], 'genus');
      expect(deckConfigRows.single['name_type'], 'commonName');
      expect(deckConfigRows.single['desired_retention'], 0.85);

      final flashcardStatRows = await db.query('flashcard_stats');
      expect(flashcardStatRows, hasLength(1));
      final stat = flashcardStatRows.single;
      expect(stat['species_id'], 'species-1');
      expect(stat['deck_id'], 'deck-1');
      expect(stat['learning_mode'], 'genus');
      expect(stat['name_type'], 'commonName');
      expect(stat['next_review_date'], 1000);
      expect(stat['stability'], 4.2);
      expect(stat['difficulty'], 3.1);
      expect(stat['last_review_date'], 500);
      expect(stat['card_state'], 2);

      final dailyCountRows = await db.query('daily_counts');
      expect(dailyCountRows, hasLength(1));
      final dailyCount = dailyCountRows.single;
      expect(dailyCount['learning_mode'], 'genus');
      expect(dailyCount['name_type'], 'commonName');
      expect(dailyCount['new_count'], 3);
      expect(dailyCount['review_count'], 7);

      // A second flashcard_stats row for the same species/mode can now
      // coexist under a different name_type thanks to the composite key.
      await db.insert('flashcard_stats', {
        'species_id': 'species-1',
        'deck_id': 'deck-1',
        'learning_mode': 'genus',
        'name_type': 'scientificName',
      });
      final rowsAfterScientificInsert = await db.query(
        'flashcard_stats',
        where: 'species_id = ? AND deck_id = ?',
        whereArgs: ['species-1', 'deck-1'],
      );
      expect(rowsAfterScientificInsert, hasLength(2));
    },
  );

  test('migrating v9 -> v10 adds sourceId and updatedAt to decks, nullable for '
      'existing rows', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 9);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.insert('decks', {'id': 'deck-1', 'name': 'Existing Deck'});

    await migrateUserDbToV10(db);

    final rows = await db.query('decks');
    expect(rows, hasLength(1));
    expect(rows.single['id'], 'deck-1');
    expect(rows.single['sourceId'], isNull);
    expect(rows.single['updatedAt'], isNull);

    await db.update(
      'decks',
      {'sourceId': 'catalog-uuid-1', 'updatedAt': 1752000000000},
      where: 'id = ?',
      whereArgs: ['deck-1'],
    );
    final updatedRows = await db.query('decks');
    expect(updatedRows.single['sourceId'], 'catalog-uuid-1');
    expect(updatedRows.single['updatedAt'], 1752000000000);
  });

  test('migrating v10 -> v11 drops the daily new-card/review limits, preserving '
      'the remaining deck_config columns', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 10);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v10DeckConfigSql);
    await db.execute(_v10DailyCountsSql);

    await db.insert('decks', {'id': 'deck-1', 'name': 'Test Deck'});
    await db.insert('deck_config', {
      'deck_id': 'deck-1',
      'desired_retention': 0.85,
      'new_cards_per_day': 5,
      'max_reviews_per_day': 50,
      'learning_mode': 'genus',
      'name_type': 'scientificName',
      'review_mode': 'multipleChoice',
    });
    await db.insert('daily_counts', {
      'deck_id': 'deck-1',
      'date': '2026-07-23',
      'learning_mode': 'genus',
      'name_type': 'scientificName',
      'new_count': 20,
      'review_count': 2,
    });

    await migrateUserDbToV11(db);

    final deckConfigRows = await db.query('deck_config');
    expect(deckConfigRows, hasLength(1));
    final config = deckConfigRows.single;
    expect(config['deck_id'], 'deck-1');
    expect(config['desired_retention'], 0.85);
    expect(config['learning_mode'], 'genus');
    expect(config['name_type'], 'scientificName');
    expect(config['review_mode'], 'multipleChoice');
    expect(config.containsKey('new_cards_per_day'), isFalse);
    expect(config.containsKey('max_reviews_per_day'), isFalse);

    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'daily_counts'",
    );
    expect(tables, isEmpty);
  });

  test('v11 -> v12 step 1 (seed) is additive: old enrichment_species_work columns '
      'survive, and the new capability/membership/unresolved-names tables are '
      'backfilled from existing data', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 11);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v11EnrichmentJobsSql);
    await db.execute(_v11EnrichmentSpeciesWorkSql);

    await db.insert('decks', {'id': 'deck-a', 'name': 'Deck A'});
    await db.insert('decks', {'id': 'deck-b', 'name': 'Deck B'});
    await db.insert('decks', {'id': 'deck-c', 'name': 'Deck C'});

    // deck-a wants iNat enrichment and still has one genuinely unresolved
    // name; deck-b does not want iNat enrichment at all but shares
    // species-1 with deck-a.
    await db.insert('enrichment_jobs', {
      'deck_id': 'deck-a',
      'status': 'completed',
      'payload_json': jsonEncode({
        'includeINatPhotos': true,
        'includeCommonNames': true,
        'unresolvedSpeciesNames': ['Unknownus fishus'],
        'stillUnresolvedNames': <String>[],
      }),
      'updated_at': 1000,
    });
    await db.insert('enrichment_jobs', {
      'deck_id': 'deck-b',
      'status': 'completed',
      'payload_json': jsonEncode({
        'includeINatPhotos': false,
        'includeCommonNames': false,
        'unresolvedSpeciesNames': <String>[],
        'stillUnresolvedNames': <String>[],
      }),
      'updated_at': 1000,
    });
    // deck-c already attempted name resolution: 'Resolved species' was
    // resolved (dropped from stillUnresolvedNames), 'Stubborn species'
    // was not — only the latter should survive into the new table.
    await db.insert('enrichment_jobs', {
      'deck_id': 'deck-c',
      'status': 'completed',
      'payload_json': jsonEncode({
        'includeINatPhotos': true,
        'includeCommonNames': true,
        'unresolvedSpeciesNames': ['Resolved species', 'Stubborn species'],
        'stillUnresolvedNames': ['Stubborn species'],
      }),
      'updated_at': 1000,
    });

    await db.insert('enrichment_species_work', {
      'species_id': 'species-1',
      'owner_deck_id': 'deck-a',
      'deck_ids_json': jsonEncode(['deck-a', 'deck-b']),
      'deck_count': 2,
      'base_state': 'succeeded',
      'inat_primary_state': 'pending',
      'species_common_names_state': 'pending',
      'inat_backfill_state': 'pending',
      'updated_at': 2000,
    });

    await v12SeedQueueTables(db);

    // Old columns/table are untouched — EnrichmentJobExecutor keeps working.
    final speciesWorkRows = await db.query('enrichment_species_work');
    expect(speciesWorkRows, hasLength(1));
    final speciesWork = speciesWorkRows.single;
    expect(speciesWork['base_state'], 'succeeded');
    expect(speciesWork['inat_primary_state'], 'pending');
    expect(speciesWork['deck_ids_json'], jsonEncode(['deck-a', 'deck-b']));

    // OR'd-across-decks consent: deck-a wants iNat, deck-b doesn't, so the
    // shared species should still get enrichment.
    expect(speciesWork['wants_inat_photos'], 1);
    expect(speciesWork['wants_common_names'], 1);

    // Membership junction rows for both decks referencing species-1.
    final membershipRows = await db.query(
      'enrichment_species_deck_membership',
      orderBy: 'deck_id',
    );
    expect(membershipRows.map((r) => r['deck_id']), ['deck-a', 'deck-b']);
    expect(membershipRows.every((r) => r['species_id'] == 'species-1'), isTrue);

    // Per-capability queue rows: base succeeded -> done, the rest pending.
    final capabilityRows = await db.query(
      'enrichment_species_capability_state',
      orderBy: 'priority_tier',
    );
    expect(capabilityRows, hasLength(4));
    final byCapability = {
      for (final row in capabilityRows) row['capability'] as String: row,
    };
    expect(byCapability['base']!['state'], 'done');
    expect(byCapability['base']!['priority_tier'], 0);
    expect(byCapability['inatPrimary']!['state'], 'pending');
    expect(byCapability['inatPrimary']!['priority_tier'], 10);
    expect(byCapability['speciesCommonNames']!['state'], 'pending');
    expect(byCapability['speciesCommonNames']!['priority_tier'], 20);
    expect(byCapability['inatBackfill']!['state'], 'pending');
    expect(byCapability['inatBackfill']!['priority_tier'], 40);

    // Unresolved names: deck-a's untouched list carries over; deck-c only
    // keeps the name that stillUnresolvedNames says is still outstanding.
    final unresolvedRows = await db.query(
      'enrichment_unresolved_names',
      orderBy: 'deck_id',
    );
    expect(unresolvedRows.map((r) => (r['deck_id'], r['name'])), [
      ('deck-a', 'Unknownus fishus'),
      ('deck-c', 'Stubborn species'),
    ]);
    expect(unresolvedRows.every((r) => r['state'] == 'pending'), isTrue);
  });

  test('v11 -> v12 step 1 (seed) on a fresh/very-old install (no prior enrichment '
      'tables) creates the new tables empty without failing', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 11);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    // Deliberately do not create any enrichment_* tables, simulating an
    // install old enough to have never reached the version that first
    // created them (those are normally only created by the trailing
    // _createCurrentUserSchema safety net).

    await v12SeedQueueTables(db);

    expect(await db.query('enrichment_species_work'), isEmpty);
    expect(await db.query('enrichment_species_capability_state'), isEmpty);
    expect(await db.query('enrichment_species_deck_membership'), isEmpty);
    expect(await db.query('enrichment_unresolved_names'), isEmpty);
  });

  test('v11 -> v12 step 2 (cutover) shrinks enrichment_species_work, deletes '
      'non-cover job-stage rows, and shrinks payload_json to just '
      'coverImageUrl', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 12);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v11EnrichmentJobsSql);
    await db.execute(_v12EnrichmentSpeciesWorkSql);
    await db.execute(_v12EnrichmentJobStagesSql);

    await db.insert('decks', {'id': 'deck-a', 'name': 'Deck A'});

    await db.insert('enrichment_jobs', {
      'deck_id': 'deck-a',
      'status': 'completed',
      'payload_json': jsonEncode({
        'coverImageUrl': 'https://example.com/cover.jpg',
        'speciesIds': ['species-1'],
        'includeINatPhotos': true,
        'includeCommonNames': true,
      }),
      'updated_at': 1000,
    });

    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-a',
      'stage': 'cover',
      'state': 'succeeded',
    });
    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-a',
      'stage': 'base',
      'state': 'succeeded',
    });
    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-a',
      'stage': 'inatPrimary',
      'state': 'pending',
    });

    await db.insert('enrichment_species_work', {
      'species_id': 'species-1',
      'owner_deck_id': 'deck-a',
      'deck_ids_json': jsonEncode(['deck-a']),
      'deck_count': 1,
      'base_state': 'succeeded',
      'inat_primary_state': 'pending',
      'species_common_names_state': 'pending',
      'inat_backfill_state': 'pending',
      'wants_inat_photos': 1,
      'wants_common_names': 1,
      'updated_at': 2000,
    });

    await v12CutoverSpeciesWorkAndJobs(db);

    final speciesWorkRows = await db.query('enrichment_species_work');
    expect(speciesWorkRows, hasLength(1));
    final speciesWork = speciesWorkRows.single;
    expect(speciesWork['species_id'], 'species-1');
    expect(speciesWork['owner_deck_id'], 'deck-a');
    expect(speciesWork['deck_count'], 1);
    expect(speciesWork['wants_inat_photos'], 1);
    expect(speciesWork['wants_common_names'], 1);
    expect(speciesWork.containsKey('base_state'), isFalse);
    expect(speciesWork.containsKey('deck_ids_json'), isFalse);

    final stageRows = await db.query('enrichment_job_stages');
    expect(stageRows, hasLength(1));
    expect(stageRows.single['stage'], 'cover');

    final jobRows = await db.query('enrichment_jobs');
    final payload =
        jsonDecode(jobRows.single['payload_json'] as String)
            as Map<String, dynamic>;
    expect(payload, {'coverImageUrl': 'https://example.com/cover.jpg'});
  });

  test('v11 -> v12 step 2 (cutover) discards enrichment_jobs rows left by the old '
      'executor in a non-terminal status, but keeps terminal ones', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 12);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v11EnrichmentJobsSql);
    await db.execute(_v12EnrichmentJobStagesSql);

    await db.insert('decks', {'id': 'deck-done', 'name': 'Deck Done'});
    await db.insert('decks', {'id': 'deck-stuck', 'name': 'Deck Stuck'});
    await db.insert('decks', {
      'id': 'deck-never-reached-cover',
      'name': 'Deck Never Reached Cover',
    });

    // Already finished before the upgrade: kept as-is.
    await db.insert('enrichment_jobs', {
      'deck_id': 'deck-done',
      'status': 'completed',
      'payload_json': jsonEncode({'coverImageUrl': null}),
      'updated_at': 1000,
    });
    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-done',
      'stage': 'cover',
      'state': 'succeeded',
    });

    // Old executor: cover already succeeded, then interrupted mid-`inatPrimary`
    // — the common case, since `cover` ran early in the old stage order.
    // Without cleanup this would be unreclaimable forever (no pending/running
    // stage row survives the cutover) and would freeze `coverTerminal` false.
    await db.insert('enrichment_jobs', {
      'deck_id': 'deck-stuck',
      'status': 'runningForeground',
      'payload_json': jsonEncode({
        'coverImageUrl': 'https://example.com/cover.jpg',
      }),
      'lease_owner': 'old-owner',
      'lease_expires_at': 500,
      'updated_at': 1000,
    });
    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-stuck',
      'stage': 'cover',
      'state': 'succeeded',
    });
    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-stuck',
      'stage': 'inatPrimary',
      'state': 'running',
    });

    // Interrupted before ever reaching the old `cover` stage: no cover row
    // at all, status stuck at `queued`.
    await db.insert('enrichment_jobs', {
      'deck_id': 'deck-never-reached-cover',
      'status': 'queued',
      'payload_json': jsonEncode({
        'coverImageUrl': 'https://example.com/cover2.jpg',
      }),
      'updated_at': 1000,
    });
    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-never-reached-cover',
      'stage': 'nameResolution',
      'state': 'succeeded',
    });

    await v12CutoverSpeciesWorkAndJobs(db);

    final remainingJobDeckIds = (await db.query(
      'enrichment_jobs',
      columns: ['deck_id'],
    )).map((row) => row['deck_id']);
    expect(remainingJobDeckIds, ['deck-done']);

    final remainingStageDeckIds = (await db.query(
      'enrichment_job_stages',
      columns: ['deck_id'],
    )).map((row) => row['deck_id']);
    expect(remainingStageDeckIds, ['deck-done']);
  });

  test('v11 -> v12 step 2 (cutover) is a no-op when enrichment_species_work is '
      'already in the shrunk shape', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 12);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v13EnrichmentSpeciesWorkSql);

    await v12CutoverSpeciesWorkAndJobs(db);

    expect(await db.query('enrichment_species_work'), isEmpty);
  });

  test('v11 -> v12 step 3 (drop taxonomy owner) drops owner_deck_id from enrichment_taxonomy_work '
      'while preserving deck_ids_json/species_ids_json', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 13);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v13EnrichmentTaxonomyWorkSql);

    await db.insert('enrichment_taxonomy_work', {
      'work_key': 'genus:taxon:1',
      'runtime_entity_key': 'genus:acropora',
      'owner_deck_id': 'deck-1',
      'deck_ids_json': jsonEncode(['deck-1', 'deck-2']),
      'species_ids_json': jsonEncode(['sp-a', 'sp-b']),
      'rank': 'genus',
      'scientific_name': 'Acropora',
      'common_names_state': 'done',
      'updated_at': 1000,
    });

    await v12DropTaxonomyOwnerDeckId(db);

    final rows = await db.query('enrichment_taxonomy_work');
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.containsKey('owner_deck_id'), isFalse);
    expect(row['work_key'], 'genus:taxon:1');
    expect(row['runtime_entity_key'], 'genus:acropora');
    expect(
      (jsonDecode(row['deck_ids_json']! as String) as List<dynamic>)
          .cast<String>(),
      ['deck-1', 'deck-2'],
    );
    expect(
      (jsonDecode(row['species_ids_json']! as String) as List<dynamic>)
          .cast<String>(),
      ['sp-a', 'sp-b'],
    );
    expect(row['common_names_state'], 'done');
  });

  test('v11 -> v12 step 3 (drop taxonomy owner) is a no-op when enrichment_taxonomy_work is '
      'already in the shrunk shape', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 13);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v14EnrichmentTaxonomyWorkSql);

    await v12DropTaxonomyOwnerDeckId(db);

    expect(await db.query('enrichment_taxonomy_work'), isEmpty);
  });

  test('v11 -> v12 step 4 (normalize taxonomy) moves species membership into the junction and '
      'drops deck_ids_json/species_ids_json/rank/scientific_name', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 14);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v14FullEnrichmentTaxonomyWorkSql);
    await db.execute(
      'CREATE INDEX idx_enrichment_taxonomy_work_runtime_entity '
      'ON enrichment_taxonomy_work(runtime_entity_key)',
    );

    await db.insert('enrichment_taxonomy_work', {
      'work_key': 'genus:taxon:1',
      'runtime_entity_key': 'genus:acropora',
      'deck_ids_json': jsonEncode(['deck-1', 'deck-2']),
      'species_ids_json': jsonEncode(['sp-a', 'sp-b']),
      'rank': 'genus',
      'scientific_name': 'Acropora',
      'common_names_state': 'done',
      'attempt_count': 2,
      'next_attempt_at': 5000,
      'last_error': 'boom',
      'last_failure_kind': 'temporary',
      'updated_at': 1000,
    });

    await v12NormalizeTaxonomySpecies(db);

    final rows = await db.query('enrichment_taxonomy_work');
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.containsKey('deck_ids_json'), isFalse);
    expect(row.containsKey('species_ids_json'), isFalse);
    expect(row.containsKey('rank'), isFalse);
    expect(row.containsKey('scientific_name'), isFalse);
    expect(row['work_key'], 'genus:taxon:1');
    expect(row['runtime_entity_key'], 'genus:acropora');
    expect(row['common_names_state'], 'done');
    expect(row['attempt_count'], 2);
    expect(row['next_attempt_at'], 5000);
    expect(row['last_error'], 'boom');
    expect(row['last_failure_kind'], 'temporary');
    expect(row['updated_at'], 1000);

    final speciesRows = await db.query(
      'enrichment_taxonomy_work_species',
      orderBy: 'species_id ASC',
    );
    expect(
      speciesRows.map((r) => [r['work_key'], r['species_id']]),
      [
        ['genus:taxon:1', 'sp-a'],
        ['genus:taxon:1', 'sp-b'],
      ],
    );

    // The runtime-entity index survives the rename-recreate (DROP INDEX frees
    // its name so the recreate doesn't silently no-op).
    final indexRows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index' "
      "AND name = 'idx_enrichment_taxonomy_work_runtime_entity'",
    );
    expect(indexRows, hasLength(1));
  });

  test('v11 -> v12 step 4 (normalize taxonomy) just creates the junction when '
      'enrichment_taxonomy_work is already slim', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 14);
    addTearDown(db.close);

    await db.execute(_legacyDecksSql);
    await db.execute(_v15EnrichmentTaxonomyWorkSql);

    await v12NormalizeTaxonomySpecies(db);

    expect(await db.query('enrichment_taxonomy_work'), isEmpty);
    expect(await db.query('enrichment_taxonomy_work_species'), isEmpty);
  });

  test('v11 -> v12 end to end: a real v11 database reaches the final schema in '
      'a single migration (capability/membership backfilled, old columns '
      'dropped, taxonomy normalized)', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 11);
    addTearDown(db.close);

    Future<bool> hasColumn(String table, String col) async {
      final info = await db.rawQuery('PRAGMA table_info($table)');
      return info.any((r) => r['name'] == col);
    }

    await db.execute(_legacyDecksSql);
    await db.execute(_v11EnrichmentJobsSql);
    await db.execute(_v12EnrichmentJobStagesSql);
    await db.execute(_v11EnrichmentSpeciesWorkSql);
    await db.execute(_v11EnrichmentTaxonomyWorkSql);

    await db.insert('enrichment_jobs', {
      'deck_id': 'deck-1',
      // Terminal status so step 2's stale-job pruning keeps it (and its cover
      // stage); a non-terminal job would be discarded along with its stages.
      'status': 'completed',
      'payload_json': jsonEncode({
        'includeINatPhotos': true,
        'includeCommonNames': false,
        'coverImageUrl': 'https://example.org/cover.jpg',
      }),
      'updated_at': 1000,
    });
    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-1',
      'stage': 'cover',
      'state': 'pending',
    });
    await db.insert('enrichment_job_stages', {
      'deck_id': 'deck-1',
      'stage': 'base',
      'state': 'pending',
    });
    await db.insert('enrichment_species_work', {
      'species_id': 'sp-a',
      'owner_deck_id': 'deck-1',
      'deck_ids_json': jsonEncode(['deck-1']),
      'deck_count': 1,
      'base_state': 'succeeded',
      'inat_primary_state': 'pending',
      'species_common_names_state': 'pending',
      'inat_backfill_state': 'pending',
      'updated_at': 1000,
    });
    await db.insert('enrichment_taxonomy_work', {
      'work_key': 'genus:acropora',
      'runtime_entity_key': 'genus:acropora',
      'owner_deck_id': 'deck-1',
      'deck_ids_json': jsonEncode(['deck-1']),
      'species_ids_json': jsonEncode(['sp-a']),
      'rank': 'genus',
      'scientific_name': 'Acropora',
      'common_names_state': 'pending',
      'updated_at': 1000,
    });

    await migrateUserDbToV12(db);

    // Step 1 — capability + membership backfilled from the old state columns.
    final capabilities = await db.query(
      'enrichment_species_capability_state',
      where: 'species_id = ?',
      whereArgs: ['sp-a'],
      orderBy: 'priority_tier ASC',
    );
    expect(
      capabilities.map((r) => [r['capability'], r['state']]),
      [
        ['base', 'done'], // 'succeeded' -> 'done'
        ['inatPrimary', 'pending'],
        ['speciesCommonNames', 'pending'],
        ['inatBackfill', 'pending'],
      ],
    );
    final membership = await db.query('enrichment_species_deck_membership');
    expect(membership.map((r) => [r['species_id'], r['deck_id']]), [
      ['sp-a', 'deck-1'],
    ]);

    // Step 2 — species_work slimmed and only the cover stage survives.
    expect(await hasColumn('enrichment_species_work', 'base_state'), isFalse);
    final stages = await db.query('enrichment_job_stages');
    expect(stages.map((r) => r['stage']), ['cover']);

    // Steps 3 + 4 — taxonomy slimmed, species moved into the junction.
    for (final col in [
      'owner_deck_id',
      'deck_ids_json',
      'species_ids_json',
      'rank',
      'scientific_name',
    ]) {
      expect(
        await hasColumn('enrichment_taxonomy_work', col),
        isFalse,
        reason: '$col should be dropped',
      );
    }
    final taxonomySpecies = await db.query('enrichment_taxonomy_work_species');
    expect(taxonomySpecies.map((r) => [r['work_key'], r['species_id']]), [
      ['genus:acropora', 'sp-a'],
    ]);
  });

  test(
    'migrating v12 -> v13 prunes deck_config/flashcard_stats rows left '
    'behind by a deck deleted before FK enforcement existed, keeping rows '
    'for decks that still exist',
    () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 12);
      addTearDown(db.close);

      await db.execute(_legacyDecksSql);
      await db.execute(_currentDeckConfigSql);
      await db.execute(_currentFlashcardStatsSql);

      await db.insert('decks', {'id': 'deck-1', 'name': 'Still here'});
      await db.insert('deck_config', {
        'deck_id': 'deck-1',
        'desired_retention': 0.85,
      });
      await db.insert('flashcard_stats', {
        'species_id': 'species-1',
        'deck_id': 'deck-1',
      });

      // Orphaned rows referencing a deck that was deleted while cascade
      // cleanup never actually fired (FK enforcement was off).
      await db.insert('deck_config', {
        'deck_id': 'deck-gone',
        'desired_retention': 0.7,
      });
      await db.insert('flashcard_stats', {
        'species_id': 'species-2',
        'deck_id': 'deck-gone',
      });

      await migrateUserDbToV13(db);

      final deckConfigRows = await db.query('deck_config');
      expect(deckConfigRows.map((r) => r['deck_id']), ['deck-1']);

      final flashcardStatRows = await db.query('flashcard_stats');
      expect(flashcardStatRows.map((r) => r['deck_id']), ['deck-1']);
    },
  );

  test(
    'once FK enforcement is on, deleting a deck cascades to its '
    'deck_config/flashcard_stats rows',
    () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 12);
      addTearDown(db.close);

      await db.execute(_legacyDecksSql);
      await db.execute(_currentDeckConfigSql);
      await db.execute(_currentFlashcardStatsSql);
      // Mirrors DatabaseHelper.userDb's onOpen, applied after migrations run.
      await db.execute('PRAGMA foreign_keys = ON');

      await db.insert('decks', {'id': 'deck-1', 'name': 'Test Deck'});
      await db.insert('deck_config', {
        'deck_id': 'deck-1',
        'desired_retention': 0.85,
      });
      await db.insert('flashcard_stats', {
        'species_id': 'species-1',
        'deck_id': 'deck-1',
      });

      await db.delete('decks', where: 'id = ?', whereArgs: ['deck-1']);

      expect(await db.query('deck_config'), isEmpty);
      expect(await db.query('flashcard_stats'), isEmpty);
    },
  );

  test(
    'migrating v15 -> v16 remaps legacy succeeded taxonomy rows to done, '
    'leaving every other state untouched',
    () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 15);
      addTearDown(db.close);

      await db.execute(_v15EnrichmentTaxonomyWorkSql);

      await db.insert('enrichment_taxonomy_work', {
        'work_key': 'genus:acropora',
        'runtime_entity_key': 'genus:acropora',
        'common_names_state': 'succeeded',
        'attempt_count': 0,
        'updated_at': 1000,
      });
      await db.insert('enrichment_taxonomy_work', {
        'work_key': 'genus:favia',
        'runtime_entity_key': 'genus:favia',
        'common_names_state': 'done',
        'attempt_count': 0,
        'updated_at': 1000,
      });
      await db.insert('enrichment_taxonomy_work', {
        'work_key': 'genus:porites',
        'runtime_entity_key': 'genus:porites',
        'common_names_state': 'pending',
        'attempt_count': 0,
        'updated_at': 1000,
      });

      await migrateUserDbToV16(db);

      final rows = await db.query(
        'enrichment_taxonomy_work',
        orderBy: 'work_key',
      );
      final statesByWorkKey = {
        for (final row in rows) row['work_key'] as String: row['common_names_state'],
      };
      expect(statesByWorkKey, {
        'genus:acropora': 'done',
        'genus:favia': 'done',
        'genus:porites': 'pending',
      });
    },
  );

  test(
    'migrating v16 -> v17 adds reference_db_version to '
    'enrichment_species_capability_state, nullable for existing rows',
    () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 16);
      addTearDown(db.close);

      await db.execute(_v16EnrichmentSpeciesCapabilityStateSql);
      await db.insert('enrichment_species_capability_state', {
        'species_id': 'sp-a',
        'capability': 'base',
        'state': 'done',
        'updated_at': 1000,
      });

      await migrateUserDbToV17(db);

      final columns = await db.rawQuery(
        'PRAGMA table_info(enrichment_species_capability_state)',
      );
      expect(
        columns.any((row) => row['name'] == 'reference_db_version'),
        isTrue,
      );

      final rows = await db.query('enrichment_species_capability_state');
      expect(rows, hasLength(1));
      expect(rows.single['species_id'], 'sp-a');
      expect(rows.single['reference_db_version'], isNull);
    },
  );

  group('v17 -> v18 folds the cover stage into enrichment_jobs', () {
    Future<Database> seedV17() async {
      final db = await openDatabase(inMemoryDatabasePath, version: 17);
      addTearDown(db.close);
      await db.execute(_v11EnrichmentJobsSql);
      await db.execute(_v12EnrichmentJobStagesSql);
      return db;
    }

    Future<bool> hasTable(Database db, String table) async {
      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name = ?",
        [table],
      );
      return rows.isNotEmpty;
    }

    Future<bool> hasColumn(Database db, String table, String column) async {
      final info = await db.rawQuery('PRAGMA table_info($table)');
      return info.any((row) => row['name'] == column);
    }

    test('carries the stage state across and keeps the rest of the row', () async {
      final db = await seedV17();
      await db.insert('enrichment_jobs', {
        'deck_id': 'deck-1',
        'status': 'runningForeground',
        'attempted_at': 500,
        'completed_at': null,
        'current_stage': 'cover',
        'payload_json': jsonEncode({'coverImageUrl': 'https://e.org/c.jpg'}),
        'failure_kind': 'temporary',
        'last_error': 'boom',
        'retry_count': 3,
        'next_attempt_at': 900,
        'lease_owner': 'owner-1',
        'lease_expires_at': 1500,
        'updated_at': 1000,
      });
      await db.insert('enrichment_job_stages', {
        'deck_id': 'deck-1',
        'stage': 'cover',
        'state': 'running',
      });

      await migrateUserDbToV18(db);

      final row = (await db.query('enrichment_jobs')).single;
      expect(row['cover_state'], 'running');
      expect(row['status'], 'runningForeground');
      expect(row['attempted_at'], 500);
      expect(row['failure_kind'], 'temporary');
      expect(row['last_error'], 'boom');
      expect(row['retry_count'], 3);
      expect(row['next_attempt_at'], 900);
      expect(row['lease_owner'], 'owner-1');
      expect(row['lease_expires_at'], 1500);
      expect(row['updated_at'], 1000);
      expect(
        jsonDecode(row['payload_json'] as String),
        {'coverImageUrl': 'https://e.org/c.jpg'},
      );

      expect(await hasTable(db, 'enrichment_job_stages'), isFalse);
      expect(await hasColumn(db, 'enrichment_jobs', 'current_stage'), isFalse);
    });

    test('a job with no stage row reads as skipped', () async {
      final db = await seedV17();
      await db.insert('enrichment_jobs', {
        'deck_id': 'deck-1',
        'status': 'completed',
        'payload_json': '{}',
        'updated_at': 1000,
      });

      await migrateUserDbToV18(db);

      expect((await db.query('enrichment_jobs')).single['cover_state'], 'skipped');
    });

    test('survives an install that never had the stages table', () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 17);
      addTearDown(db.close);
      await db.execute(_v11EnrichmentJobsSql);
      await db.insert('enrichment_jobs', {
        'deck_id': 'deck-1',
        'status': 'queued',
        'payload_json': '{}',
        'updated_at': 1000,
      });

      await migrateUserDbToV18(db);

      expect((await db.query('enrichment_jobs')).single['cover_state'], 'skipped');
    });

    test('is a no-op when there is no enrichment_jobs table', () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 17);
      addTearDown(db.close);

      await migrateUserDbToV18(db);

      expect(await hasTable(db, 'enrichment_jobs'), isFalse);
    });

    test('leaves the indexes in place', () async {
      final db = await seedV17();
      await db.insert('enrichment_jobs', {
        'deck_id': 'deck-1',
        'status': 'queued',
        'payload_json': '{}',
        'updated_at': 1000,
      });

      await migrateUserDbToV18(db);

      final indexes = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index' "
        "AND tbl_name = 'enrichment_jobs'",
      );
      final names = {for (final row in indexes) row['name']};
      expect(names, containsAll(<String>[
        'idx_enrichment_jobs_status_updated',
        'idx_enrichment_jobs_lease',
        'idx_enrichment_jobs_next_attempt',
        'idx_enrichment_jobs_cover_state',
      ]));
    });
  });
  group('the whole migration ladder lands on the current schema', () {
    /// v1 shape of flashcard_stats, with the SM-2 columns that v5 drops.
    const v1FlashcardStatsSql = '''
CREATE TABLE flashcard_stats (
  species_id       TEXT NOT NULL,
  deck_id          TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
  next_review_date INTEGER,
  interval         INTEGER DEFAULT 0,
  repetition       INTEGER DEFAULT 0,
  ease_factor      REAL    DEFAULT 2.5,
  stability        REAL    DEFAULT 0.0,
  difficulty       REAL    DEFAULT 0.0,
  last_review_date INTEGER,
  PRIMARY KEY (deck_id, species_id)
)
''';

    Future<Map<String, Object?>> freshSchema() async {
      final db = await openInMemoryUserDatabase();
      addTearDown(db.close);
      return schemaSnapshot(db);
    }

    /// Opens a database stuck at [version] with nothing in it yet. The FTS
    /// table is pre-created for the same host reason
    /// [seedFtsTableForTestHost] documents — [UserDbSchema.upgrade] ends by
    /// building the current schema, fts4 table included.
    Future<Database> openAtVersion(int version) async {
      final db = await openDatabase(inMemoryDatabasePath, version: version);
      addTearDown(db.close);
      await seedFtsTableForTestHost(db);
      return db;
    }

    test('a v1 database reaches the same schema as a fresh install', () async {
      final db = await openAtVersion(1);
      await db.execute(_legacyDecksSql);
      await db.execute(v1FlashcardStatsSql);

      await UserDbSchema.upgrade(db, 1, UserDbSchema.version);

      expect(await schemaSnapshot(db), await freshSchema());
    });

    test('a v2 database reaches the same schema as a fresh install', () async {
      final db = await openAtVersion(2);
      await db.execute(_legacyDecksSql);
      // v2 == v1 plus card_state/step_index, minus nothing yet.
      await db.execute(v1FlashcardStatsSql);
      await db.execute(
        'ALTER TABLE flashcard_stats ADD COLUMN card_state INTEGER DEFAULT 0',
      );
      await db.execute(
        'ALTER TABLE flashcard_stats ADD COLUMN step_index INTEGER DEFAULT 0',
      );

      await UserDbSchema.upgrade(db, 2, UserDbSchema.version);

      expect(await schemaSnapshot(db), await freshSchema());
    });

    test('a v5 database reaches the same schema as a fresh install, keeping '
        'its deck_config and flashcard_stats data', () async {
      final db = await openAtVersion(5);
      await db.execute(_legacyDecksSql);
      await db.execute(_legacyDeckConfigSql);
      await db.execute(_legacyFlashcardStatsSql);
      await db.execute(_legacyDailyCountsSql);

      await db.insert('decks', {'id': 'deck-1', 'name': 'Test Deck'});
      await db.insert('deck_config', {
        'deck_id': 'deck-1',
        'desired_retention': 0.85,
        'maximum_interval': 1825,
        'learning_steps': '2,20',
        'relearning_steps': '15',
      });
      await db.insert('flashcard_stats', {
        'species_id': 'species-1',
        'deck_id': 'deck-1',
        'next_review_date': 1000,
        'stability': 4.2,
        'difficulty': 3.1,
        'last_review_date': 500,
        'card_state': 2,
        'step_index': 1,
      });

      await UserDbSchema.upgrade(db, 5, UserDbSchema.version);

      expect(await schemaSnapshot(db), await freshSchema());

      final config = (await db.query('deck_config')).single;
      expect(config['deck_id'], 'deck-1');
      expect(config['desired_retention'], 0.85);
      expect(config['maximum_interval'], 1825);
      expect(config['learning_steps'], '2,20');
      expect(config['relearning_steps'], '15');
      expect(config['learning_mode'], 'species');
      expect(config['name_type'], 'commonName');
      expect(config['review_mode'], 'flip');

      final stat = (await db.query('flashcard_stats')).single;
      expect(stat['species_id'], 'species-1');
      expect(stat['deck_id'], 'deck-1');
      expect(stat['learning_mode'], 'species');
      expect(stat['name_type'], 'commonName');
      expect(stat['next_review_date'], 1000);
      expect(stat['stability'], 4.2);
      expect(stat['difficulty'], 3.1);
      expect(stat['last_review_date'], 500);
      expect(stat['card_state'], 2);
      expect(stat['step_index'], 1);
    });
  });

  test('migrating v2 -> v3 creates deck_config without the daily limits v4 '
      'goes on to add', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 2);
    addTearDown(db.close);
    await db.execute(_legacyDecksSql);

    await migrateUserDbToV3(db);

    final columns = await db.rawQuery('PRAGMA table_info(deck_config)');
    expect(
      {for (final column in columns) column['name']},
      {
        'deck_id',
        'desired_retention',
        'maximum_interval',
        'learning_steps',
        'relearning_steps',
      },
    );
  });

  test('migrating v3 -> v4 adds daily_counts and the daily-limit columns to '
      'the deck_config v3 created', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 3);
    addTearDown(db.close);
    await db.execute(_legacyDecksSql);
    await migrateUserDbToV3(db);
    await db.insert('decks', {'id': 'deck-1', 'name': 'Test Deck'});
    await db.insert('deck_config', {
      'deck_id': 'deck-1',
      'desired_retention': 0.85,
    });

    await migrateUserDbToV4(db);

    final config = (await db.query('deck_config')).single;
    expect(config['desired_retention'], 0.85);
    expect(config['new_cards_per_day'], 20);
    expect(config['max_reviews_per_day'], 200);

    await db.insert('daily_counts', {
      'deck_id': 'deck-1',
      'date': '2026-04-28',
      'new_count': 3,
      'review_count': 7,
    });
    final counts = (await db.query('daily_counts')).single;
    expect(counts['new_count'], 3);
    expect(counts['review_count'], 7);
    expect(counts.containsKey('learning_mode'), isFalse);
    expect(counts.containsKey('name_type'), isFalse);
  });

  group('v18 -> v19 drops the pre-region runtime_common_names cache', () {
    /// The shape the table had before iNaturalist common names carried a
    /// region — a JSON list in `names`, and a primary key.
    const legacyRuntimeCommonNamesSql = '''
CREATE TABLE runtime_common_names (
  entity_key     TEXT NOT NULL,
  entity_type    TEXT NOT NULL,
  language_code  TEXT NOT NULL,
  names          TEXT NOT NULL,
  fetched_at     INTEGER NOT NULL,
  PRIMARY KEY (entity_key, language_code)
)
''';

    test('the old shape is dropped and rebuilt current', () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 18);
      addTearDown(db.close);
      await db.execute(legacyRuntimeCommonNamesSql);
      await db.insert('runtime_common_names', {
        'entity_key': 'Clupea harengus',
        'entity_type': 'species',
        'language_code': 'de',
        'names': '["Hering"]',
        'fetched_at': 1,
      });

      await migrateUserDbToV19(db);

      expect(await _tableExistsInTest(db, 'runtime_common_names'), isFalse);
    });

    test('the current shape is left alone, rows and all', () async {
      final db = await openInMemoryUserDatabase();
      addTearDown(db.close);
      await db.insert('runtime_common_names', {
        'entity_key': 'Clupea harengus',
        'entity_type': 'species',
        'language_code': 'de',
        'name': 'Hering',
        'fetched_at': 1,
      });

      await migrateUserDbToV19(db);

      final row = (await db.query('runtime_common_names')).single;
      expect(row['name'], 'Hering');
    });

    test('a database that never had the table is untouched', () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 18);
      addTearDown(db.close);

      await expectLater(migrateUserDbToV19(db), completes);
    });

    /// The regression this migration exists for: without it, reconciliation
    /// cannot add `name` (NOT NULL, no default) to the old table and raises,
    /// which propagates out of onUpgrade and makes the database unopenable.
    test('the full ladder gets such a database open again', () async {
      final db = await openDatabase(inMemoryDatabasePath, version: 1);
      addTearDown(db.close);
      await seedFtsTableForTestHost(db);
      await db.execute(_legacyDecksSql);
      // v2 adds card_state to flashcard_stats with a bare ALTER, so a v1
      // database has to bring the table along.
      await db.execute('''
CREATE TABLE flashcard_stats (
  species_id       TEXT NOT NULL,
  deck_id          TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
  next_review_date INTEGER,
  interval         INTEGER DEFAULT 0,
  repetition       INTEGER DEFAULT 0,
  ease_factor      REAL    DEFAULT 2.5,
  stability        REAL    DEFAULT 0.0,
  difficulty       REAL    DEFAULT 0.0,
  last_review_date INTEGER,
  PRIMARY KEY (deck_id, species_id)
)
''');
      await db.execute(legacyRuntimeCommonNamesSql);

      await UserDbSchema.upgrade(db, 1, UserDbSchema.version);

      final columns = await db.rawQuery('PRAGMA table_info(runtime_common_names)');
      expect(
        columns.map((column) => column['name']),
        containsAll(<String>['name', 'place_id', 'place_position']),
      );
      expect(columns.map((column) => column['name']), isNot(contains('names')));
    });
  });

  group('v19 -> v20 re-queues search-resolved and unnamed higher taxa', () {
    late Database db;

    Future<void> addNames(String entityKey, String entityType, String name) =>
        db.insert('runtime_common_names', {
          'entity_key': entityKey,
          'entity_type': entityType,
          'language_code': name == '__empty__' ? '__none__' : 'en',
          'name': name,
          'fetched_at': 1,
        });

    /// A search document plus its full-text row, linked by rowid the way
    /// `RuntimeCommonNameSearchRepository` keeps them.
    Future<void> addSearchDocument(String entityKey, String commonName) async {
      final rowid = await db.insert('runtime_common_name_search_documents', {
        'entity_key': entityKey,
        'entity_id': entityKey,
        'entity_type': 'families',
        'scientific_name': entityKey.split(':').last,
        'common_name_en': commonName,
        'normalized_search_text': commonName.toLowerCase(),
      });
      await db.insert('runtime_common_name_search_fts', {
        'rowid': rowid,
        'scientific_name': entityKey.split(':').last,
        'common_name_en': commonName,
      });
    }

    Future<void> addFinishedWork(String workKey, String entityKey) async {
      await db.insert('enrichment_taxonomy_work', {
        'work_key': workKey,
        'runtime_entity_key': entityKey,
        'common_names_state': 'done',
        'attempt_count': 2,
        'next_attempt_at': 5,
        'last_error': 'earlier failure',
        'last_failure_kind': 'temporary',
        'updated_at': 1,
      });
      await db.insert('enrichment_taxonomy_work_species', {
        'work_key': workKey,
        'species_id': 'sp1',
      });
    }

    Future<List<String>> ftsMatches(String term) async => [
      for (final row in await db.rawQuery(
        'SELECT common_name_en FROM runtime_common_name_search_fts '
        'WHERE runtime_common_name_search_fts MATCH ?',
        [term],
      ))
        row['common_name_en'] as String,
    ];

    setUp(() async {
      db = await openInMemoryUserDatabase();
      addTearDown(db.close);

      // Resolved by the old search — possibly to another taxon.
      await db.insert('external_identifier_cache', {
        'entity_id': 'family:sebastidae',
        'provider': 'inaturalist',
        'external_id': '47285',
        'last_synced_at': 1,
      });
      await addNames('family:sebastidae', 'families', 'Scorpionfishes');
      await addSearchDocument('family:sebastidae', 'Scorpionfishes');
      await addFinishedWork('family:taxon:47285', 'family:sebastidae');

      // Not found by the old search.
      await addNames('class:elasmobranchii', 'classes', '__empty__');
      await addFinishedWork('class:elasmobranchii', 'class:elasmobranchii');

      // Named through a reference-database id.
      await addNames('genus:barbus', 'genera', 'Barbels');
      await addSearchDocument('genus:barbus', 'Barbels');
      await addFinishedWork('genus:taxon:86989', 'genus:barbus');

      // Species keep everything, cached ids included.
      await db.insert('external_identifier_cache', {
        'entity_id': 'sp1',
        'provider': 'inaturalist',
        'external_id': '701',
        'last_synced_at': 1,
      });
      await addNames('species:sp1', 'species', 'Flatback sea turtle');
      await addNames('species:sp2', 'species', '__empty__');
    });

    test('discards the names, markers and cached ids of those taxa only', () async {
      await UserDbSchema.upgrade(db, 19, UserDbSchema.version);

      final names = await db.query(
        'runtime_common_names',
        columns: ['entity_key', 'name'],
        orderBy: 'entity_key',
      );
      expect(names.map((row) => '${row['entity_key']}=${row['name']}'), [
        'genus:barbus=Barbels',
        'species:sp1=Flatback sea turtle',
        'species:sp2=__empty__',
      ]);
      final cachedIds = await db.query('external_identifier_cache');
      expect(cachedIds.map((row) => row['entity_id']), ['sp1']);
    });

    test('takes the discarded names out of search, full-text index included', () async {
      await UserDbSchema.upgrade(db, 19, UserDbSchema.version);

      final documents = await db.query('runtime_common_name_search_documents');
      expect(documents.map((row) => row['entity_key']), ['genus:barbus']);
      expect(await ftsMatches('Scorpionfishes'), isEmpty);
      expect(await ftsMatches('Barbels'), ['Barbels']);
    });

    test('resets the work of those taxa to pending, keeping the rows', () async {
      await UserDbSchema.upgrade(db, 19, UserDbSchema.version);

      final work = {
        for (final row in await db.query('enrichment_taxonomy_work'))
          row['runtime_entity_key']: row,
      };
      expect(work.keys, unorderedEquals([
        'family:sebastidae',
        'class:elasmobranchii',
        'genus:barbus',
      ]));
      for (final entityKey in ['family:sebastidae', 'class:elasmobranchii']) {
        expect(work[entityKey], containsPair('common_names_state', 'pending'));
        expect(work[entityKey], containsPair('attempt_count', 0));
        expect(work[entityKey], containsPair('next_attempt_at', null));
        expect(work[entityKey], containsPair('last_error', null));
        expect(work[entityKey], containsPair('last_failure_kind', null));
      }
      expect(work['family:sebastidae'], containsPair('work_key', 'family:taxon:47285'));
      expect(work['genus:barbus'], containsPair('common_names_state', 'done'));
      expect(work['genus:barbus'], containsPair('attempt_count', 2));
      final members = await db.query('enrichment_taxonomy_work_species');
      expect(members, hasLength(3));
    });
  });

  test('migrating v13 -> v14 adds species_photo_gap_ack', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 13);
    addTearDown(db.close);
    await db.execute(_legacyDecksSql);
    await db.insert('decks', {'id': 'deck-1', 'name': 'Test Deck'});

    await migrateUserDbToV14(db);

    await db.insert('species_photo_gap_ack', {
      'deck_id': 'deck-1',
      'species_id': 'species-1',
      'acknowledged_at': 1700,
    });
    final row = (await db.query('species_photo_gap_ack')).single;
    expect(row['deck_id'], 'deck-1');
    expect(row['species_id'], 'species-1');
    expect(row['acknowledged_at'], 1700);
  });

  test('v20 -> v21 adds the iNat taxon stamp to the iNat data, leaving the '
      'rows already there unstamped', () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 20);
    addTearDown(db.close);
    await seedFtsTableForTestHost(db);
    await db.execute('''
      CREATE TABLE inat_photo_cache (
        species_id TEXT NOT NULL, photo_url TEXT NOT NULL, thumb_url TEXT,
        attribution TEXT, license_code TEXT, fetched_at INTEGER NOT NULL,
        PRIMARY KEY (species_id, photo_url))''');
    await db.execute('''
      CREATE TABLE runtime_common_names (
        entity_key TEXT NOT NULL, entity_type TEXT NOT NULL,
        language_code TEXT NOT NULL, name TEXT NOT NULL, position INTEGER,
        place_id INTEGER, place_position INTEGER,
        fetched_at INTEGER NOT NULL)''');
    await db.insert('inat_photo_cache', {
      'species_id': 'sp1',
      'photo_url': 'https://inat/1',
      'fetched_at': 1,
    });
    await db.insert('runtime_common_names', {
      'entity_key': 'species:sp1',
      'entity_type': 'species',
      'language_code': 'en',
      'name': 'Snail',
      'fetched_at': 1,
    });

    await UserDbSchema.upgrade(db, 20, UserDbSchema.version);

    for (final table in ['inat_photo_cache', 'runtime_common_names']) {
      final row = (await db.query(table)).single;
      expect(row.containsKey('inat_taxon_id'), isTrue, reason: table);
      expect(row['inat_taxon_id'], isNull, reason: table);
    }
  });

  test('v21 -> v22 adds the subdeck tables', () async {
    final db = await openInMemoryUserDatabase();
    addTearDown(db.close);
    const tables = [
      'deck_subdecks',
      'deck_subdeck_species',
      'deck_subdeck_unresolved_names',
    ];
    for (final table in tables.reversed) {
      await db.execute('DROP TABLE $table');
    }

    await UserDbSchema.upgrade(db, 21, UserDbSchema.version);

    for (final table in tables) {
      expect(await _tableExistsInTest(db, table), isTrue, reason: table);
    }
  });

  test('v22 -> v23 adds the subdeck customizations table', () async {
    final db = await openInMemoryUserDatabase();
    addTearDown(db.close);
    await db.execute('DROP TABLE deck_subdeck_customizations');

    await UserDbSchema.upgrade(db, 22, UserDbSchema.version);

    expect(
      await _tableExistsInTest(db, 'deck_subdeck_customizations'),
      isTrue,
    );
  });

  test('v24 -> v25 adds the fallback marking to the capability rows, leaving '
      'the rows already there unmarked', () async {
    final db = await openInMemoryUserDatabase();
    addTearDown(db.close);
    await db.execute('DROP TABLE enrichment_species_capability_state');
    await db.execute('''
      CREATE TABLE enrichment_species_capability_state (
        species_id TEXT NOT NULL, capability TEXT NOT NULL,
        state TEXT NOT NULL DEFAULT 'pending',
        priority_tier INTEGER NOT NULL DEFAULT 0,
        attempt_count INTEGER NOT NULL DEFAULT 0, next_attempt_at INTEGER,
        last_error TEXT, last_failure_kind TEXT,
        reference_db_version INTEGER, updated_at INTEGER NOT NULL,
        PRIMARY KEY (species_id, capability))''');
    await db.insert('enrichment_species_capability_state', {
      'species_id': 'sp1',
      'capability': 'base',
      'state': 'permanentFailure',
      'updated_at': 1,
    });

    await UserDbSchema.upgrade(db, 24, UserDbSchema.version);

    final row = (await db.query('enrichment_species_capability_state')).single;
    for (final column in ['fallback_reason', 'fallback_host', 'fallback_at']) {
      expect(row.containsKey(column), isTrue, reason: column);
      expect(row[column], isNull, reason: column);
    }
  });

  test('v25 -> v26 adds the learning mode to the subdecks, leaving the '
      'subdecks already there in their deck\'s mode', () async {
    final db = await openInMemoryUserDatabase();
    addTearDown(db.close);
    await db.execute('PRAGMA foreign_keys = OFF');
    await db.execute('DROP TABLE deck_subdecks');
    await db.execute('''
      CREATE TABLE deck_subdecks (
        deck_id TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
        subdeck_id TEXT NOT NULL, name TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        PRIMARY KEY (deck_id, subdeck_id))''');
    await db.insert('deck_subdecks', {
      'deck_id': 'd1',
      'subdeck_id': 'corals',
      'name': 'Korallen',
    });

    await UserDbSchema.upgrade(db, 25, UserDbSchema.version);

    final row = (await db.query('deck_subdecks')).single;
    expect(row.containsKey('learning_mode'), isTrue);
    expect(row['learning_mode'], isNull);
  });
}

Future<bool> _tableExistsInTest(Database db, String table) async {
  final rows = await db.rawQuery(
    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ? LIMIT 1",
    [table],
  );
  return rows.isNotEmpty;
}
