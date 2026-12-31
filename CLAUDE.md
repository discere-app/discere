# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Discere** is a Flutter flashcard learning app for studying biological species (primarily marine life). Users create decks of species cards and review them using the FSRS 6 spaced-repetition algorithm.

## Common Commands

```bash
# Install dependencies
flutter pub get

# Generate localization files (required after changing l10n/*.arb files)
flutter gen-l10n

# Run code generation (required after changing models with @JsonSerializable or adding new mocks)
dart run build_runner build

# Run the app
flutter run

# Run all unit tests
flutter test

# Run a single test file
flutter test test/learning/service/decks_service_test.dart

# Run the architecture dependency tests (enforces the module boundaries below)
flutter test test/architecture/

# Run integration tests
flutter test integration_test/

# Check the live deck catalog this build reads (needs network; the release workflow runs it before building)
flutter test release_check/

# Lint
flutter analyze
```

## Commit Messages

Never add AI attribution to commit messages — no `Co-Authored-By: Claude …`, no "Generated with Claude Code", nothing similar. A commit message contains only the description of the change. The same holds for pull request descriptions (see below): nothing the project publishes carries an attribution footer, whoever or whatever wrote it.

Keep commit messages short and focused on the functional/domain-level change (what changed and why, from a product/architecture perspective). Do not report mechanical details like line counts, line numbers, or file-by-file diff stats — that's what `git diff`/`git log --stat` are for.

## Pull Requests

No AI attribution in a PR description either — no "🤖 Generated with
[Claude Code]" footer, no `Co-Authored-By`, nothing similar. The description
ends with its last real sentence (or the `Closes` line). This holds even when
tooling suggests adding such a footer: this file overrides that.

Every PR that finishes an issue closes it from its description with the
English keyword: `Closes #123`, one line per issue it finishes. GitHub
recognises only the English keywords (`Closes`/`Fixes`/`Resolves`), so a
German "Schließt #123" reads correctly to a person and does nothing to the
issue — it stays open after the merge, and the open list quietly fills up
with work that has long since landed. The rest of the description stays
German.

**The `Closes` line must not be the last line of the description.** GitHub
silently does not register it there — it shows up as a plain mention instead
of a closing link, and the issue survives the merge. Put at least one line
after it (a sentence about where the work came from, say). Verify it took,
because the failure is invisible in the rendered description:

```sh
gh pr view <n> --json closingIssuesReferences
```

An empty answer right after opening the PR means nothing — it resolves with a
few seconds' lag. An empty answer a minute later means the link is not there.

If a PR was merged without the line, or with a line that did not register,
close the issue by hand (`gh issue close <n> -c "Erledigt mit #<pr>. …"`),
saying what the end state actually is rather than just "done".

## What's New

`distribution/whatsnew/{de-DE,en-US}/whatsnew` are flat, append-only Play Store "recent changes" changelogs — one line per entry, in both locales, prefixed `Neu:`/`Fix:`/`Änderung:` (`New:`/`Fix:`/`Change:` in English). They aren't reset per release, so entries accumulate across versions until manually pruned around a version bump.

Before opening or merging a PR, check whether it contains a user-facing change (new feature, a fix a user would actually notice, a UX change) as opposed to a pure refactor, internal cleanup, or dev/CI-only change. If it does, add one matching line to both locale files — this is easy to forget once the change itself is already reviewed and merged, so check it explicitly rather than assuming it was done alongside the code change. A PR that bundles multiple distinct user-facing changes (e.g. two unrelated features landed together) gets one line per change, not one line per PR.

## Documentation

Docs (`docs/`, `CLAUDE.md`, module READMEs) describe only the current state and known open problems — not history. No "was X, now Y", no "this replaced the old …", no "bug fixed in …" narratives; justify the current design from current reasoning. Past states, migrations, and the motivation-by-diff belong in the git history, not the docs. The only exception is when the current behavior can't be understood without it (e.g. a migration-step comment) or the user explicitly asks for history/rationale to be written down.

Code comments and test documentation are in English; commit messages and issues are in German, like PR descriptions.

## In-App Tutorials

Four first-run coach-mark tours (`tutorial_coach_mark`) walk users through UI that isn't obvious from its icon alone: `lib/app/main_screen/main_screen_tutorial.dart` (`MainScreenTutorial` — deck favorite action, deck edit action, watchlist tab), `lib/catalog/species_detail/species_detail_tutorial.dart` (`SpeciesDetailTutorial` — add-to-deck action, and add-to-comparison action, a step with its own `hasSeenSpeciesDetailCompareTutorial` flag), `lib/learning/decks/edit/edit_deck_tutorial.dart` (`EditDeckTutorial` — the learning settings section, where learning mode/name type/review mode are changed, and the subdeck section, where a deck is divided and parts of it switched off, a step with its own `hasSeenEditDeckSubdecksTutorial` flag), and `lib/learning/flashcard/flashcard_tutorial.dart` (`FlashcardTutorial` — flip card, rating buttons or multiple-choice option picker depending on review mode, watchlist button during review, whose description also points at the add-to-comparison button beside it on the back of the card — the back is never shown during the tour, so that button gets no step of its own; the intro step also notes when the deck's learning mode asks for a genus/family name rather than a species name). All four show through `showCoachMarkTour` and build each step's text with `CoachMarkContent` (`lib/shared/ui/coach_mark_tour.dart`), which take the text styles from the app theme explicitly, since the package's overlay brings its own SDK `Material`. Their copy lives in the `tutorial*` keys in `lib/l10n/*.arb`. `DeckPageState._maybeShowFlashcardTutorial` (in `deck_page.dart`) decides *when* to show `FlashcardTutorial`, matching the same page/tutorial-class split used for the other three.

After any change to app behavior that one of these targets or describes — a button moved, renamed, removed, or its `GlobalKey` dropped; a flow that now works differently — check whether the affected tutorial still points at a real target and whether its description still matches what the user actually sees, and update it if not. A stale `GlobalKey` target throws at runtime; a stale description just quietly misleads new users.

Adding a *step* to an existing multi-step tour (e.g. `MainScreenTutorial`'s `deckEdit` step, added after its original two-step `hasSeenTutorial`-gated tour) needs its own `hasSeen*` flag, checked independently of the tour's original flag — otherwise a user who already dismissed the tour before the new step existed will never see it, since the whole tour is gated behind one flag they already flipped. See `hasSeenDeckEditTutorial` / `MainScreenTutorial.includePreviouslySeenSteps` for the pattern: show only the new step (no re-announcing intro, no replaying already-seen steps) when the original flag is already set.

## Architecture

The app is organized as **feature-based vertical slices** under `lib/`, not a horizontal ui/service/persistence split. Each slice owns its own models, repositories, services, and widgets. A one-directional dependency matrix between slices is enforced automatically (ARCH-01) — run `flutter test test/architecture/` after moving code between slices:

```
shared        → (nothing from discere — dependency-free foundation)
external      → shared
diagnostics   → shared
catalog       → external, shared
enrichment    → catalog, external, diagnostics, shared
learning      → catalog, enrichment, external, shared
app           → catalog, enrichment, external, diagnostics, learning, shared
```

`lib/theme/` and `lib/l10n/` are infrastructure and sit outside this graph — implicitly importable from anywhere.

Layering runs **UI → service → repository** inside every slice: a page or
widget talks to a service, a service to a repository, a repository to SQLite.
A model knows none of them.

### Architecture rules

Every rule has an ID, and the test that fails prints it. Change a rule here
and change its test in the same commit — the point of the ID is that the two
cannot drift apart silently.

Rows whose test is *not yet* are agreed rules with violations still in the
tree; they keep their ID so the gap is visible rather than implied.

| ID | Rule | Test |
|---|---|---|
| ARCH-01 | Slice dependency matrix (above) | `module_dependency_test.dart` |
| ARCH-02 | No import cycles within a slice | `module_dependency_test.dart` |
| ARCH-03 | User-facing text goes through `AppLocalizations`; no raw exception text in UI | `l10n_convention_test.dart` |
| ARCH-04 | `Logger`, never bare `debugPrint()`, and no per-class flag in front of a log call — `Logger` already drops `debug`/`info` outside `kDebugMode` | `logging_convention_test.dart` |
| ARCH-05 | A page with a `Scaffold` and no `BottomNavigationBar` wraps its body in `SafeArea` | `safe_area_convention_test.dart` |
| ARCH-06 | Only `service/`, `repository/` and the composition root import `**/repository/**` | `layer_boundary_test.dart` |
| ARCH-07 | File-size budget: 250 code lines for a new file under `lib/` (comments and blanks excluded). Two lists of existing exceptions: a shrinking ratchet for files that want splitting, and a reason-carrying permanent list for files whose length is not a factoring problem | `file_size_budget_test.dart` |
| ARCH-08 | No `export` directives under `lib/` | `no_reexport_test.dart` |
| ARCH-09 | No constructor defaults to a freshly built `*Repository`/`*Service` | `dependency_injection_test.dart` |
| ARCH-10 | Models are immutable: no assignable public field under `**/model/**` | `model_immutability_test.dart` |
| ARCH-11 | Layer direction inside a slice (model → nothing above it; repository → nothing above it; `enrichment/pipeline/` not from `enrichment/queue/`) | `layer_boundary_test.dart` |
| ARCH-12 | Every `integration_test/*_test.dart` is registered in `all_tests.dart`, and scopes its `setUp`/`tearDown` to a `group` — `all_tests.dart` calls every file's `main()`, so a root-level callback runs before every test in the suite | `integration_test_registration_test.dart` |
| ARCH-13 | No migration under `lib/shared/persistence/migration/` reads a `create_*.sql` schema asset — each spells its tables out inline, in the shape they had at that version | `migration_sql_asset_test.dart` |
| ARCH-14 | Every reference-DB FTS lookup keeps the `IN (SELECT id FROM *_fts WHERE MATCH ?)` form, or reads the FTS table alone as a statement of its own (`SELECT <columns> FROM <t>_fts WHERE <t>_fts MATCH ?`, optionally with `LIMIT`) — no `JOIN` or comma join onto an FTS table and no correlated FTS subquery, which would make the planner scan 138K+ species per query | `fts_query_shape_test.dart` |
| ARCH-15 | Every `integration_test/*_test.dart` is listed in exactly one shard of the CI matrix in `.github/workflows/flutter_ci.yml` — that list, not `all_tests.dart`, is what CI runs; a file in no shard never runs at all, one in two shards runs twice. Baselined (three files have never been in any shard) | `ci_shard_coverage_test.dart` |
| ARCH-16 | No `on DatabaseException`, no `is DatabaseException` and no `isDatabaseClosedError()` outside `lib/shared/persistence/closed_database_tolerance.dart` (a handler that catches everything asks its `isClosedDatabaseError`): a call tolerates only a database closed underneath it (`toleratingClosedDatabase`) and lets every other database error propagate; answering a fallback for any database error (`fallingBackOnDatabaseError`, which logs the real ones as warnings) is reserved for a listed set of callers, each with its reason | `database_exception_handling_test.dart` |
| ARCH-17 | Every user-DB column named like a reference ID (`species_id`, `entity_id`, `entity_key`, `taxon_id`, also prefixed or plural) is rewritten by `referenceIdTables` (or a dedicated rewrite such as `rewriteSearchDocumentEntityIds`), or exempted with a reason; no entry names a column the schema assets do not declare | `reference_id_tables_coverage_test.dart` |

The rules share `import_graph.dart` (an import graph built from directive
text, no `analyzer` dependency) and `arch_assertions.dart` (vacuity guards
plus a two-way violation ratchet), both covered by `import_graph_test.dart`.
A scanner that stops matching would otherwise pass green forever, so every
rule states a floor for what it read *and* what it recognised.

### Not enforced — check these in review

No test covers the following, and none realistically could. They are listed
so it is clear that "the architecture tests pass" is not the same as "this
follows the conventions":

- **Widget splitting.** Once a page accumulates several large, self-contained
  private widgets, each moves into its own file (see below). ARCH-07 only
  catches the extreme end of this — a page can be badly organised at 200
  lines, and the budget will not say so.
- **Feature ownership vs. slice-level flat dirs.** Whether a file belongs in
  `learning/service/` or inside one feature folder depends on who actually
  calls it (see below).
- **New domain vocabulary is an enum, not a string.** A value that is
  persisted or compared across files gets an enum with an explicit `wireName`
  and a `fromWire`, mapped to a string only at the SQL boundary — see
  `EnrichmentCapability`/`EnrichmentWorkState`. Bare string literals for a
  domain concept spread silently and are invisible to the compiler.
- **Naming.** Structural class suffixes (`Page` = own route, `Tab`,
  `Section`, `Api`, …) state what a class is, descriptive ones
  (`Card`/`Tile`/`Item`, …) are free, and widget key strings are snake_case
  `<feature>_<element>` — see [`docs/architecture-overview.md`](docs/architecture-overview.md)
  §2 ("Naming").

Within a slice, the common pattern is `page` (StatefulWidget) → `presenter` → `view_model`, with a separate `repository/` doing raw SQL and a `service/` for business logic. Derived-state logic (dirty-tracking, review-mode validity, result merging, label/icon mapping for an enum) belongs in a small presenter class next to the widget, not inline in `State` — see `learning/decks/edit/edit_deck_presenter.dart` (dirty-tracking), `learning/decks/deck_mode_presenter.dart` (review-mode validity), `learning/flashcard/deck_session_presenter.dart`, `catalog/search/search_results_presenter.dart`, `learning/decks/learning_mode_style.dart` for the pattern. Not everything has been extracted this way yet — check the specific file first before assuming it has a presenter.

Once a page's file accumulates several large, self-contained private widgets — alternate full-screen states, dialogs, sections — split each into its own file in the same directory, one file per widget, with the class made public (no leading `_`) even though it's only used from one place. See `learning/flashcard/`, `learning/decks/edit/`, and `app/bootstrap/` for the pattern. This is orthogonal to the presenter pattern above, not a replacement for it — a presenter holds pure derived-state computation, not async orchestration coupled to `BuildContext`/`setState`/`mounted`, which stays directly in the State class regardless of size. See [`docs/architecture-overview.md`](docs/architecture-overview.md) §2 ("Widget organization") for the fuller rationale and more examples.

A file only belongs in a slice's flat `model/`/`repository/`/`service/` if it's genuinely used by two or more feature folders (or by `app/` for composition) — check actual callers, not the file's name or type. If every real caller sits inside one feature folder — including "called only by another file that already lives in that feature folder" — it belongs inside that feature folder instead, even if it's a service/repository rather than a widget. A slice-level service that mixes a genuinely shared surface with one feature's internal engine should be split along that boundary rather than left as one class — see `learning/service/flashcard_service.dart` (deck config/stat/notification surface, shared with `decks/` and `app/`) vs. `learning/flashcard/service/flashcard_review_service.dart` (FSRS grading, due-card sourcing, photo-gap tracking — used only from within `flashcard/`). Once a feature folder's own repository/service files start to accumulate (roughly 3+), split them into their own `service/`/`repository/` subfolders — see `learning/flashcard/service/` and `learning/flashcard/repository/`, mirroring the split `enrichment/queue/` and `enrichment/pipeline/` already use. That count is about tidiness, and ARCH-06 overrides it: a feature-owned service that imports a repository gets its `service/` subfolder from the very first file, because only `service/`/`repository/` (at any depth) and the composition root may import `**/repository/**` — see `learning/decks/service/deck_update_applier.dart`, the single file in its folder. Moving such a file up to the slice's flat `service/` instead would satisfy ARCH-06 too, but at the cost of the ownership rule above, and it is the ownership that says where a reader will look for it. Presenters/view_models/widgets stay flat in the feature folder itself either way — only the persistence/business-logic layers get pulled into subfolders.

### Dependency Injection

Services and repositories are constructed once and wired via Provider in `lib/app/bootstrap/bootstrap_app.dart` (`_setupCriticalServices()`), which returns the `List<SingleChildWidget>` passed to the root `MultiProvider`. The actual per-slice construction lives in `lib/app/wiring/{shared,diagnostics,external,catalog,learning,enrichment}_wiring.dart` — `bootstrap_app.dart` itself only orchestrates the setup sequence (splash/timeout/retry, the order dependencies must be built in) and assembles the provider list. `lib/main.dart` only sets up the Flutter binding/splash screen, reads the app's `PackageInfo` (the one source of its version — About page, diagnostics, the User-Agent of every request) and calls `runApp(BootstrapApp(...))`. Services are injected via required constructor parameters — no `?? Default()` fallbacks and no default values that construct a `*Repository`/`*Service` (ARCH-09; `app/bootstrap/` is exempt, since building collaborators is what the composition root is for). See `enrichment_wiring.dart` for the pattern; observable services use `ChangeNotifierProvider.value()`, stateless ones use `Provider.value()`. Cross-slice dependencies that would violate the matrix above are inverted with a port interface plus local adapter classes, constructed in the relevant wiring file — see `_DeckSpeciesSnapshotAdapter` and friends in `enrichment_wiring.dart` (enrichment→learning) and `DiagnosticsSink`/`LocalDiagnostics` in `shared/service/diagnostics_sink.dart` / `diagnostics/service/local_diagnostics.dart` (shared→diagnostics, needed because `LoggingHttpClient` lives in `shared` but the diagnostics implementation sits above it).

### Dual-Database Design

The app maintains two separate SQLite databases:

- **`discere_reference.db`** – Read-only. Contains species taxonomy data generated by the ETL pipeline (`etl/`). Never written to at runtime. **Not bundled in the app** (it outgrew the app bundle at ~400MB) — downloaded at runtime by `lib/shared/persistence/reference_database_provisioner.dart` from a small `manifest.json` hosted alongside the deck data in `discere-data`, which lists the newest release per schema version (version, download URL, checksum) under `schemas` and repeats the newest schema-1 release at its top level for app builds that predate `schemas`; the app installs the newest release whose schema it supports (`ReferenceDbManifest` in `reference_db_manifest.dart`). `bootstrap_app.dart` gates app startup on this: if a local copy already exists it's used immediately (with a silent background update check); on first launch / cleared app data it shows a blocking download screen instead. See [GitHub issue #54](https://github.com/discere-app/discere/issues/54) for the full design and `etl/FLUTTER_INTEGRATION.md` for the integration walkthrough.
- **`discere_user.db`** – Read-write, stored in app documents directory. Contains user decks, flashcard review stats, and runtime-cached data (e.g. enrichment job state, runtime common names).

Both are opened via the static singleton `lib/shared/persistence/database_helper.dart`, which only opens whatever file already exists at the expected path — provisioning the reference DB is `ReferenceDatabaseProvisioner`'s job, not `DatabaseHelper`'s.

A reference DB is only ever replaced in the bootstrap: an update found during a session (where the session stands with it — found, declined, downloading, staged — is `ReferenceDbUpdateService`'s, in `lib/shared/persistence/`) is staged next to the active file and installed on the next start, or right away through an in-app restart (`AppRestart`), which runs the same bootstrap. The restart closes the user DB, so a write that takes more than one step runs inside `UserDataWrites.run` (`lib/shared/persistence/user_data_writes.dart`), which the restart waits for — never around anything that waits for the user. When the installed reference DB changes, IDs it has superseded are listed in its `entity_aliases`; on every start, before building any service, the bootstrap rewrites the user DB (and the watchlist) through them with `ReferenceIdMigration` (`lib/shared/persistence/reference_id/`), whose `reference_id_tables.dart` lists every place that stores a reference ID — a new one has to be added there, see [`docs/architecture-overview.md`](docs/architecture-overview.md) §5.3. Right after, `INatProvenanceReconciler` (`lib/enrichment/pipeline/service/`) discards stored iNat photos and names whose stamped taxon (`inat_taxon_id`) the entity no longer maps to — a new place that stores iNat data has to carry that stamp or be discarded along with data that does, see [`docs/enrichment.md`](docs/enrichment.md) ("Herkunft der iNat-Daten"). Last, and only once that reconciliation has run for the installed version, `SpeciesImageStorageSweeper` (`lib/enrichment/media/service/`) keeps the downloaded images to the species the app still needs: whenever the installed version or the set of needed species changed, it lets every other species' iNat photos and image work go and cuts `external_images/` and `reference_images/` back to what remains. The needed species are gathered by the bootstrap step `sweepSpeciesImageStorage` (`lib/app/bootstrap/species_image_storage_step.dart`) — every deck's, the watchlist's and every comparison list's species. A new place that needs species and downloads image files for them has to be added to that set, or the next sweep deletes its images.

The user DB's current shape comes from the `create_*.sql` assets listed in `UserDbSchema.schemaAssetPaths`, applied by `lib/shared/persistence/schema/schema_reconciler.dart`: it creates missing tables, adds missing columns and builds missing indexes, in that order, on both the create and the post-migration path. Migrations describe the schema *as it was* (ARCH-13) and so cannot state the current one; reconciliation does, derived from the assets rather than from a repair list someone has to remember to extend. It is structural only — it never writes or rewrites a row, because a wrongly backfilled review stat shifts a due date silently while a missing column fails loudly. A column added to an asset therefore has to be nullable or carry a default, and needs a `UserDbSchema.version` bump besides — reconciliation runs only on create and upgrade, so without one an existing database never gets the column; see [`docs/architecture-overview.md`](docs/architecture-overview.md) §5.1.

### Key Directories

- `lib/shared/` – Dependency-free foundation: `persistence/` (`DatabaseHelper`), cross-cutting services (notifications, preferences, network availability, logging, image handling), and generic utils. Keep it that way — anything domain-specific (a notification payload shaped around one feature's model, a formatter with only one consumer) belongs in the slice that owns it, not here, even if that means a small generic primitive here plus a thin feature-specific wrapper above it (see `HostCooldownTracker`, a generic per-host failure/cooldown tracker fed by `LoggingHttpClient`, vs. the enrichment-specific notification title/body computation in `enrichment/queue/service/inat_enrichment_queue_service.dart`'s `_syncBackgroundNotificationContent`, which feeds `EnrichmentForegroundServiceKeeper`).
- `lib/external/` – HTTP clients for third-party APIs, one subfolder per provider (`inaturalist/` with its response models). Split by what a caller asks for rather than by provider: `INatApiClient` addresses the API, `INatTaxonIdResolver`/`INatTaxonDetails` sit under everything else (both memoised, since enrichment resolves the same taxon for many species at once), and `INatPhotoApi`/`INatCommonNameApi`/`INatSearchApi`/`INatMetadataApi` are what consumers inject — each takes only the area it uses. The rules applied to the responses (which photo licenses are usable, how common names rank) sit in database-free files beside them. Depends only on `shared`; knows nothing about the app's domain slices. New external services get their own subfolder here.
- `lib/diagnostics/` – Local, on-device diagnostics: structured event/telemetry recording and HTTP-failure logging (`service/local_diagnostics.dart`), its SQLite-backed storage (`repository/`), and the `Logger` persistence toggle (`service/log_diagnostics_persistence.dart`). `shared/util/logging_http_client.dart` (which lives below this module) depends only on the `DiagnosticsSink` port in `shared/service/diagnostics_sink.dart`, implemented by `LocalDiagnostics` here. Enrichment-specific diagnostics config (`configureEnrichmentCompletionSummary`) stays in `enrichment/queue/service/enrichment_completion_diagnostics_persistence.dart` rather than here — it's a feature-specific wrapper, not a generic diagnostics primitive.
- `lib/catalog/` – Species/taxonomy catalog: search, species detail, taxonomy detail, watchlist, comparison lists. `repository/` (raw SQL against both DBs), plus `search/`, `species_detail/`, `taxonomy_detail/`, `watchlist/`, `comparison/`, `common/taxon_identity|taxon_classification|species_facts/`. `comparison/` owns the user's comparison lists — named lists of species shown one below the other with their pictures and a few facts — with its own `service/` (`ComparisonListService`) and `repository/` (the `comparison_list*` tables of the user DB); every other screen reaches it only through `showAddToComparisonSheet`, and its overview sits in the watchlist tab. A `ComparisonPage` is opened only through `ComparisonPageOpener`, provided from `enrichment_wiring.dart` with the species pictures and the app's species detail page (`app/species_detail_route.dart`), so that neither the overview nor the sheet's "Show" action needs them handed down. The slice-level `service/` holds only what more than one of those uses — `SpeciesSearchService`, `WatchlistService`, `SourceService`; a service a single feature owns lives in that feature's own `service/`, as `species_detail/service/` and `taxonomy_detail/service/` do.
- `lib/enrichment/` – Producer-consumer background pipeline that fetches and caches species photos and common names from iNaturalist. Four feature-based subfolders: `queue/` (deck-level job tracking/orchestration/UI-facing status — `INatEnrichmentQueueService`, the façade, with `DeckEnrichmentScheduler` scheduling decks into the queue and releasing them, `CoverJobRunner`/`EnrichmentJobRepository` for the deck cover image, the queue’s only job), `pipeline/` (the species-level work queue and its two independently-scheduled workers — `BaseWorker` for reference images, `INatWorker` as the single rate-limited iNaturalist consumer — plus the queue's repositories and the actual fetch services. The queue tables are addressed by four repositories split along what each caller does — `EnrichmentOwnershipRepository` (ownership/consent, the one write path that spans three tables in a transaction, with its dedup and additive-consent rules in the database-free `SpeciesOwnershipPlanner`), `EnrichmentWorkClaimRepository` (seed and claim), `EnrichmentWorkOutcomeRepository` (how an attempt ended), `EnrichmentWorkMaintenanceRepository` (operational resets) — plus `DeckEnrichmentProjectionRepository` for reads, whose deck-facing rules sit in the database-free `DeckProjectionBuilder`. Table names and state wire values are shared through `enrichment_work_tables.dart`), `media/` (on-demand species-image display via `SpeciesMediaService`, including the bundled `resolveAllFromCache` a review session resolves all its due cards through and `resolveSpeciesFromCache` for a caller that already holds its species, unrelated to the background queue), `ports/` (shared cross-cutting port interfaces). What `queue/` and `pipeline/` both need sits at slice level so the dependency runs one way only (`queue/` orchestrates `pipeline/`, never the reverse — ARCH-11): `model/` holds `EnrichmentCapability` and `EnrichmentWorkState` (the wire vocabulary of the queue tables, mapped to strings only at the SQL boundary — as is `CoverFetchState` in `queue/model/`) plus `DeckEnrichmentProjection`, and `service/` holds `EnrichmentFailureClassifier` and `DeckMembershipLock`, which keeps deck scheduling and the `INatWorker`'s straggler round from interleaving (both write deck membership, and the ownership planner treats the scheduling snapshot as authoritative). Runs entirely in the UI isolate, kept alive on Android by `EnrichmentForegroundServiceKeeper`'s foreground-service notification; `lib/app/background/inat_background_task.dart` is now only a no-op Workmanager callback for wakeups scheduled by old app versions. See [`docs/enrichment.md`](docs/enrichment.md) for the full architecture (worker responsibilities, retry/resume state machine, consent model, cross-deck dedup). Also owns `media/` — `SpeciesMediaService`, the composition point over `catalog` (species/images) used by `learning` and `app`, and `LocalSpeciesImageService`, which resolves a species' pictures to files on disk. That one takes and returns `catalog` models but belongs here: what it knows is media acquisition (where images are stored, why iNaturalist-hosted ones download serially), and both directories it writes to are filled by this slice's own workers.
- `lib/learning/` – Core flashcard/deck feature: `decks/`, `flashcard/` (review UI plus its own `service/` — `DeckSessionService` orchestrating a review session, `FlashcardReviewService` for FSRS 6 grading/due-card sourcing/photo-gap tracking, `FsrsService` the algorithm itself, `MultipleChoiceDistractorPoolService` for taxonomy-aware multiple-choice distractors, `TaxonomyDistractorPools` holding one session's pools and building each card scope's pool on first use — and `repository/` for `SpeciesPhotoGapAckRepository`; multiple-choice/genus/common-vs-scientific-name review modes), the slice-level `repository/`, `service/` (`DecksService` — decks with their subdecks, `FlashcardService` — deck config/stat/notification surface shared with `decks/` and `app/`, not review-engine internals, which live under `flashcard/service/`; `AnswerableCardsService`, the one answer to which species are cards, leaving out species without an answer in their learning mode and species of switched-off subdecks, and the loader of `DeckLearningModes` (`model/`), the one answer to which learning mode each species is asked in — the deck's, or its subdeck's where that sets its own; a review session reads it once with the deck config, and sourcing, counting, grading, distractors and the card's rank note all ask it rather than `DeckConfig.learningMode`; `DeckMergeService` with the database-free `DeckSupersession`, which merges a catalog entry that `supersedes` local decks into them — progress follows the species), `model/`, plus import/export and sharing. The deck JSON format — `formatVersion` (missing = 1; raised only for a change an older app would misread, its rules in `learning/model/deck_format.dart`; a deck of a newer version is turned down, never read in part; the catalog keeps one index per version and the app reads `data/decks/v<supportedVersion>/index.json`), `speciesNames` as the union, optional `subdecks`, catalog-only `supersedes`, optional `translations` of the deck's and subdecks' names and description, resolved in the app language while reading (`DeckTranslations`), and the optional `learningMode`/`nameType`/`reviewMode` a new deck starts with (written from the deck config when sharing, ignored by updates), plus an optional `learningMode` per subdeck, which a subdeck created from the JSON starts with — on import, or when an update brings it new — while a stored subdeck keeps its own (written from the stored subdeck when sharing, no new format version) — and the merge are described in [`docs/architecture-overview.md`](docs/architecture-overview.md) §7.5.
- `lib/app/` – Composition root: `bootstrap/` (`bootstrap_app.dart`'s setup orchestration plus its full-screen states) + `wiring/` (per-slice DI wiring), top-level pages (`main_screen_page.dart`, `settings_page.dart`, etc.), background task entrypoints.
- `lib/l10n/` – ARB localization files (DE, EN primary; FR, ES stubs)
- `etl/` – Standalone bash/duckdb/sqlite pipeline that builds `discere_reference.db` from fishbase/sealifebase data sources, plus `publish_release.sh` (publishes a built DB as a versioned release + manifest) and `scripts/build_test_fixture.sh` (filters a built DB down to the small curated fixture used by tests)

### State Management Patterns

- `Consumer<T>` / `Provider.of<T>()` for reactive UI updates
- `FutureBuilder` for one-shot async data loads
- `setState()` after navigation returns to force re-fetch
- `ChangeNotifier` for services that drive UI rebuilds (`DecksService`)
- Presenter/view_model classes (see `catalog/`) for screens with non-trivial derived state, decoupled from the widget for testability

### Code Generation

Three generated outputs — all require running `build_runner` or `gen-l10n` after changes:

1. `*.g.dart` files – JSON serialization via `json_serializable`
2. `test/*/mocks.dart` files – Test mocks via `mockito` (configured in `build.yaml`)
3. `lib/l10n/app_localizations*.dart` – Localization (via `flutter gen-l10n`)

### Model Serialization

Two conventions, by data source:

- **JSON/API models** (`BaseDeck`, `CreateDeck`, `SearchResult`, ...) use `json_serializable` (`@JsonSerializable()` + generated `fromJson`/`toJson`).
- **Models built from a single SQL row** (`Picture`, `FlashcardStat`, `DeckConfig`, `LocalePlaceMapping`, ...) get a `factory X.fromMap(Map<String, dynamic> map)` (and `toMap()` where the model is also written back) directly on the model — not a private mapper method living in the repository. `Picture` has two such factories (`fromMap` for the FishBase/SeaLifeBase `pictures` table, `fromINatCacheRow` for the differently-shaped `inat_photo_cache` table); pick a distinct factory name per source shape rather than overloading `fromMap`.

Models assembled by a repository from **multiple queries/joins** (`Species`, `Classification`, `TaxonomyDetail`, `EnrichmentJobRecord`) are a different concern — that's result-assembly, not row deserialization, so it stays as repository logic rather than a model factory.

### Error Messages & Localization

All user-facing text goes through `AppLocalizations` (`context.loc.*`, generated from `lib/l10n/*.arb`) — never a hardcoded string literal in `Text(...)`/`SnackBar`/`AlertDialog`.

This extends to caught errors: `AppException.message` (`lib/shared/model/app_exception.dart`) and any exception's `toString()` are English-only, meant for logs/diagnostics — never interpolate them into UI text (`context.loc.errorX(e.toString())`, `Text('$error')`, `Text('${loc.error}: ${snapshot.error}')`). Use `AppExceptionLocalization.describeError(error)` (`lib/shared/extensions/app_exception_localization.dart`) instead: it maps the exception's *type* (`NetworkException`, `ServerException`, anything else) to one of a small set of localized, parameter-free strings (`errorNetwork`, `errorServer`, `errorGeneric`), and can be composed into an existing parameterized message, e.g. `context.loc.errorSaveImage(context.loc.describeError(e))`.

ARCH-03 scans `lib/` for the common violations of this: hardcoded `Text()` literals, `.toString()` fed into a `context.loc.*(...)` call, a raw error interpolated into `Text(...)`.

Every `MaterialApp` that sets localizations — the app's, the bootstrap shells', and those in tests — takes `appLocalizationsDelegates` (`lib/shared/l10n/app_localizations_delegates.dart`), not the generated `AppLocalizations.localizationsDelegates`: the generated list names the `flutter_localizations` delegates, whose Material localizations the `material_ui` widgets do not find, so their own texts (tooltips, dialog buttons, pickers) would stay English.

### Testing

- **Unit tests** in `test/`, mirroring the `lib/` slice structure 1:1 (`test/catalog/`, `test/enrichment/`, `test/learning/`, `test/shared/`, `test/diagnostics/`, `test/app/`, `test/external/`) — a file under `lib/learning/decks/foo.dart` has its test at `test/learning/decks/foo_test.dart`. Shared mockito-generated mocks live at top-level `test/mocks.dart` (source) / `test/mocks.mocks.dart` (generated), imported by relative path since `test/` isn't part of the `discere` package.
- **Architecture tests** in `test/architecture/` – one file per rule, each carrying its ARCH-ID (see the table under Architecture above). Run them whenever you add a cross-slice import, move a file between layers, or change how a collaborator is constructed.
- **Integration tests** in `integration_test/` – test files covering full user flows end-to-end
- **Release checks** in `release_check/` – tests against live data a release depends on, such as the deck catalog index of the app's format version in discere-data (`deck_catalog_test.dart`, which also requires `devDeckCatalogIndexUrlOverride` to be `null`). They need the network and the current state of another repository, so they sit outside `test/`, which a plain `flutter test` runs, and run only when named — by `.github/workflows/release.yml` before it builds.
- **IMPORTANT:** When creating a new integration test file, two lists need it. Add it to `integration_test/all_tests.dart` (import + `main()` call), the bundled entrypoint local development runs and CI builds the test APK from; wrap the file's tests in a `group` and put `setUp`/`tearDown` inside it, because `all_tests.dart` calls every file's `main()`, so a callback registered at the root of one file runs before every test in the whole suite — including resetting the database another file just seeded. Both halves are enforced by ARCH-12. And add it to exactly one shard's `files:` list in the integration-test matrix in `.github/workflows/flutter_ci.yml` (the shard whose slice it exercises) — that matrix, one `flutter test` process per file, is what CI actually executes, so a file only in `all_tests.dart` never runs there. Enforced by ARCH-15.
- **Reference-DB test fixture**: `test/fixtures/discere_reference_test.db` is a small (~1MB), curated subset of the real reference DB (generated by `etl/scripts/build_test_fixture.sh` from a species list in `etl/scripts/test_fixture_species.txt`), checked into git. Repository tests (`test/catalog/repository/species_repository_*_test.dart`) read it directly via `dart:io` since they run on the host; integration tests read it via `rootBundle` (it's a declared `pubspec.yaml` asset, since `integration_test/test_utils.dart` runs on-device) and seed it into place before `app.main()` so tests never need real network access. If a test starts relying on a species not in the fixture, add it to `test_fixture_species.txt` and rerun the build script.
  - This fixture is a deliberate, accepted exception to "the reference DB isn't bundled" above: Flutter's asset system has no test-only scoping (unlike e.g. Gradle's `testImplementation`) — anything under `pubspec.yaml`'s `flutter: assets:` ships in every build, including real releases, because `integration_test/test_utils.dart` needs `rootBundle` access to get it onto the device at all. At ~1.4MB this is negligible next to the 400MB it replaces, so it's kept simple rather than reconstructing the fixture from raw SQL at test time (which would avoid bundling it, at the cost of duplicating schema in test code).
- CI runs via `.github/workflows/flutter_ci.yml` (codegen → analyze → unit/integration tests → build APK + iOS); only the iOS build runs on macOS, every other job on Ubuntu
- The Flutter version is pinned in exactly one place, `environment: flutter:` in `pubspec.yaml` (an exact version). CI and release read it from there (`flutter-version-file`), and `pub get` refuses any other Flutter version — which relies on the `sdk` lower bound staying at 3.9 or above, since below that pub ignores the upper bound of the Flutter constraint. A Flutter update changes that one line, with the same version installed locally.
- Test coverage is uneven across the codebase; some previously-untested repositories/services now have coverage (`catalog/repository/`, `enrichment/pipeline/service/base_worker.dart`/`inat_worker.dart`, `learning/flashcard/deck_page.dart`'s presenter logic), but plenty of files still don't. Check for existing tests before assuming a change is covered, and prefer adding tests when touching complex logic rather than assuming it.

### Platform assumptions

Some of the app's assumptions depend on how a platform builds its libraries and can only be checked on a device. The tests that hold them must pass on every supported platform before that platform is officially supported. CI currently runs integration tests on Android only (see [#310](https://github.com/discere-app/discere/issues/310)).

- `integration_test/fts_match_term_test.dart` — the FTS4 query syntax depends on how SQLite is compiled for the platform (Android: standard syntax, where `-` is NOT), and `ftsMatchTerm` has to keep a typed term parseable under both the standard and the enhanced syntax.

### ETL Pipeline

The `etl/` directory is a separate tool (bash + duckdb + sqlite) for regenerating `discere_reference.db`. It has its own `README.md` (in German) and `FLUTTER_INTEGRATION.md`. It is not part of the Flutter build. Each data source is a plugin, run in the order its `depends_on_sources` dictates; how sources supplement each other's entities, and how much of that is built, is in `etl/docs/datenquellen.md`.

Publishing a new reference-DB version to end users (i.e. making `ReferenceDatabaseProvisioner` actually download it) is a separate, manual, maintainer-only step: `etl/publish_release.sh` (needs the `gh` CLI, authenticated via `gh auth login`, with push access to `github.com/discere-app/discere-data`). See [GitHub issue #54](https://github.com/discere-app/discere/issues/54) for the hosting/versioning design.
