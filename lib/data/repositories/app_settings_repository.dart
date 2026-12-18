import 'dart:math' as math;

import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import '../database/app_database_exception.dart';
import '../models/review_and_settings.dart';
import 'repository_base.dart';

/// Access lifecycle state controlled by fixed calendar checkpoints and hard
/// expiration dates.
enum ApkAccessPhase {
  active,
  checkpoint1Required,
  checkpoint2Required,
  hardExpired,
}

/// Snapshot of the current APK access state after evaluating monotonic clock
/// tracking, fixed checkpoint unlock flags, and skip counts.
class ApkAccessState {
  const ApkAccessState({
    required this.phase,
    required this.skipCount,
    required this.effectiveNowUtc,
  });

  final ApkAccessPhase phase;
  final int skipCount;
  final DateTime effectiveNowUtc;

  int? get activeCheckpointNumber => switch (phase) {
        ApkAccessPhase.checkpoint1Required => 1,
        ApkAccessPhase.checkpoint2Required => 2,
        _ => null,
      };

  /// Blocking overlay wait duration when user skips for the [skipCount]-th time:
  /// 30s -> 60s -> 90s -> ...
  static Duration blockDurationForSkipCount(int skipCount) {
    final n = math.max(1, skipCount);
    return Duration(seconds: n * 30);
  }

  /// Usage window granted after dismissing a skip notice:
  /// 20m -> 15m -> 10m -> 5m (5-minute minimum floor).
  static Duration sessionLimitForSkipCount(int skipCount) {
    final n = math.max(1, skipCount);
    final minutes = math.max(5, 25 - n * 5);
    return Duration(minutes: minutes);
  }
}

/// Key/value settings store.
class AppSettingsRepository extends RepositoryBase {
  AppSettingsRepository(super.db, super.clock);

  static const interfaceLanguageKey = 'interface_language';
  static const themeModeKey = 'theme_mode';
  static const apkInstalledAtKey = 'apk_installed_at_ms';
  static const apkLastSeenAtKey = 'apk_last_seen_at_ms';
  static const apkReleaseIdKey = 'apk_release_id';
  static const apkCheckpoint1UnlockedKey = 'apk_checkpoint_1_unlocked';
  static const apkCheckpoint2UnlockedKey = 'apk_checkpoint_2_unlocked';
  static const apkCheckpoint1SkipsKey = 'apk_checkpoint_1_skips';
  static const apkCheckpoint2SkipsKey = 'apk_checkpoint_2_skips';

  /// Identifier of the current APK build release. Preserves the user's SQLite
  /// database across updates while tracking which release is running.
  static const currentApkReleaseId = 'yadla-1.0.5+5';

  /// Fixed UTC calendar checkpoints and hard stop date embedded in this build.
  static final checkpoint1DateUtc = DateTime.utc(2027, 1, 5);
  static final checkpoint2DateUtc = DateTime.utc(2027, 2, 5);
  static final hardExpirationDateUtc = DateTime.utc(2027, 3, 1);

  // Precomputed hashes for Instagram Highlights keys:
  // Checkpoint 1: YDL-7K4
  // Checkpoint 2: YDL-9M2
  static const _checkpoint1KeyHash = '9242d9cf:47e73987';
  static const _checkpoint2KeyHash = '973d7845:47e721c9';

  /// Interface languages planned for the app (Karakalpak, Uzbek, Russian).
  static const supportedLanguages = {'kaa', 'uz', 'ru'};

  /// Supported theme modes (`light` for Day mode, `dark` for Night mode).
  static const supportedThemeModes = {'light', 'dark'};

  Future<AppSetting?> get(String key) => guardDb('Get setting', () async {
        final rows =
            await db.query('app_settings', where: 'key = ?', whereArgs: [key]);
        return rows.isEmpty ? null : AppSetting.fromMap(rows.first);
      });

  Future<List<AppSetting>> getAll() => guardDb('List settings', () async {
        final rows = await db.query('app_settings', orderBy: 'key');
        return rows.map(AppSetting.fromMap).toList();
      });

  /// Inserts or replaces the value for [key].
  Future<AppSetting> set(String key, String value) =>
      guardDb('Set setting', () async {
        final k = requireText(key, 'Setting key');
        await db.insert(
          'app_settings',
          {'key': k, 'value': value, 'updated_at': nowMs()},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return (await get(k))!;
      });

  Future<void> delete(String key) => guardDb('Delete setting', () async {
        final n = await db.delete('app_settings', where: 'key = ?', whereArgs: [key]);
        if (n == 0) {
          throw AppDatabaseException(
              DbErrorKind.notFound, 'Setting "$key" not found.');
        }
      });

  /// Returns the stored interface language code, or null if never chosen.
  Future<String?> getInterfaceLanguage() async =>
      (await get(interfaceLanguageKey))?.value;

  Future<void> setInterfaceLanguage(String code) async {
    if (!supportedLanguages.contains(code)) {
      throw AppDatabaseException(DbErrorKind.validation,
          'Unsupported interface language "$code". Use one of $supportedLanguages.');
    }
    await set(interfaceLanguageKey, code);
  }

  /// Returns the stored theme mode (`'light'` or `'dark'`), or null if unset.
  Future<String?> getThemeMode() async => (await get(themeModeKey))?.value;

  Future<void> setThemeMode(String mode) async {
    if (!supportedThemeModes.contains(mode)) {
      throw AppDatabaseException(
        DbErrorKind.validation,
        'Unsupported theme mode "$mode". Use one of $supportedThemeModes.',
      );
    }
    await set(themeModeKey, mode);
  }

  /// Evaluates fixed-date checkpoint and hard-expiration access rules while
  /// maintaining monotonic last-seen clock protection.
  Future<ApkAccessState> evaluateApkAccess({
    DateTime? asOf,
    String releaseId = currentApkReleaseId,
  }) async {
    final currentMs =
        asOf != null ? asOf.toUtc().millisecondsSinceEpoch : nowMs();
    final storedRelease = (await get(apkReleaseIdKey))?.value;
    final storedInstallStr = (await get(apkInstalledAtKey))?.value;
    final storedLastSeenStr = (await get(apkLastSeenAtKey))?.value;

    if (storedRelease != releaseId) {
      await set(apkReleaseIdKey, releaseId);
    }
    if (storedInstallStr == null) {
      await set(apkInstalledAtKey, currentMs.toString());
    }

    final storedLastSeenMs =
        storedLastSeenStr != null ? int.tryParse(storedLastSeenStr) : null;
    final effectiveNowMs =
        storedLastSeenMs != null && storedLastSeenMs > currentMs
            ? storedLastSeenMs
            : currentMs;

    if (storedLastSeenMs == null || currentMs > storedLastSeenMs) {
      await set(apkLastSeenAtKey, currentMs.toString());
    }

    final effectiveUtc =
        DateTime.fromMillisecondsSinceEpoch(effectiveNowMs, isUtc: true);

    if (effectiveNowMs >= hardExpirationDateUtc.millisecondsSinceEpoch) {
      return ApkAccessState(
        phase: ApkAccessPhase.hardExpired,
        skipCount: 0,
        effectiveNowUtc: effectiveUtc,
      );
    }

    if (effectiveNowMs >= checkpoint2DateUtc.millisecondsSinceEpoch) {
      final unlocked = (await get(apkCheckpoint2UnlockedKey))?.value == '1';
      if (!unlocked) {
        final skips =
            int.tryParse((await get(apkCheckpoint2SkipsKey))?.value ?? '') ?? 0;
        return ApkAccessState(
          phase: ApkAccessPhase.checkpoint2Required,
          skipCount: math.max(0, skips),
          effectiveNowUtc: effectiveUtc,
        );
      }
      return ApkAccessState(
        phase: ApkAccessPhase.active,
        skipCount: 0,
        effectiveNowUtc: effectiveUtc,
      );
    }

    if (effectiveNowMs >= checkpoint1DateUtc.millisecondsSinceEpoch) {
      final unlocked = (await get(apkCheckpoint1UnlockedKey))?.value == '1';
      if (!unlocked) {
        final skips =
            int.tryParse((await get(apkCheckpoint1SkipsKey))?.value ?? '') ?? 0;
        return ApkAccessState(
          phase: ApkAccessPhase.checkpoint1Required,
          skipCount: math.max(0, skips),
          effectiveNowUtc: effectiveUtc,
        );
      }
    }

    return ApkAccessState(
      phase: ApkAccessPhase.active,
      skipCount: 0,
      effectiveNowUtc: effectiveUtc,
    );
  }

  /// Advances the monotonic last-seen clock if [utcTime] is newer than stored.
  Future<void> recordObservedTime(DateTime utcTime) async {
    final observedMs = utcTime.toUtc().millisecondsSinceEpoch;
    final storedLastSeenStr = (await get(apkLastSeenAtKey))?.value;
    final storedLastSeenMs =
        storedLastSeenStr != null ? int.tryParse(storedLastSeenStr) : null;
    if (storedLastSeenMs == null || observedMs > storedLastSeenMs) {
      await set(apkLastSeenAtKey, observedMs.toString());
    }
  }

  static String _normalizeCheckpointKey(String raw) =>
      raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');

  static String _hashCheckpointKey(String normalized) {
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final code in normalized.codeUnits) {
      h1 = ((h1 * 65599) ^ code) & 0xFFFFFFFF;
      h2 = ((h2 * 33) ^ code) & 0xFFFFFFFF;
    }
    final hex1 = h1.toRadixString(16).padLeft(8, '0');
    final hex2 = h2.toRadixString(16).padLeft(8, '0');
    return '$hex1:$hex2';
  }

  /// Validates [inputKey] for [checkpointNumber] (1 or 2) and unlocks it if
  /// matching. Key 1 cannot unlock Checkpoint 2 and vice versa.
  Future<bool> submitCheckpointKey(
    int checkpointNumber,
    String inputKey,
  ) async {
    final normalized = _normalizeCheckpointKey(inputKey);
    if (normalized.isEmpty) return false;
    final digest = _hashCheckpointKey(normalized);

    if (checkpointNumber == 1 && digest == _checkpoint1KeyHash) {
      await set(apkCheckpoint1UnlockedKey, '1');
      return true;
    }
    if (checkpointNumber == 2 && digest == _checkpoint2KeyHash) {
      await set(apkCheckpoint2UnlockedKey, '1');
      return true;
    }
    return false;
  }

  /// Increments and persists the skip counter for [checkpointNumber] (1 or 2),
  /// returning the new skip count (`>= 1`).
  Future<int> recordCheckpointSkip(int checkpointNumber) async {
    final key = checkpointNumber == 2
        ? apkCheckpoint2SkipsKey
        : apkCheckpoint1SkipsKey;
    final current = int.tryParse((await get(key))?.value ?? '') ?? 0;
    final next = math.max(0, current) + 1;
    await set(key, next.toString());
    return next;
  }

  /// Returns `true` once [hardExpirationDateUtc] (`2027-03-01`) has been reached.
  Future<bool> checkIsApkExpired({
    DateTime? asOf,
    String releaseId = currentApkReleaseId,
  }) async {
    final state = await evaluateApkAccess(asOf: asOf, releaseId: releaseId);
    return state.phase == ApkAccessPhase.hardExpired;
  }
}
