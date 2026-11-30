// ============================================================
// PlantOriginNotifier — State management for dynamic plant origins
// ============================================================

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../data/repositories/plant_origin_repository.dart';
import '../../../../domain/models/plant_origin.dart';

final plantOriginLoadingProvider = StateProvider<bool>((ref) => false);

class PlantOriginNotifier extends Notifier<List<PlantOrigin>> {
  static const String _cacheKey = 'sp_cached_plant_origins';
  bool _disposed = false;
  bool _hasServerData = false;

  @override
  List<PlantOrigin> build() {
    _disposed = false;
    _hasServerData = false;
    ref.onDispose(() => _disposed = true);
    Future.microtask(_initOrigins);
    return PlantOriginRepository.kDefaultOrigins;
  }

  Future<void> _initOrigins() async {
    await _restoreFromCache();
    await _loadFromRemote();
  }

  Future<void> _restoreFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty || _disposed || _hasServerData) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final cached = decoded
            .whereType<Map>()
            .map((m) => PlantOrigin.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        if (cached.isNotEmpty && !_disposed && !_hasServerData) {
          state = cached;
        }
      }
    } catch (_) {}
  }

  Future<void> _persistToCache(List<PlantOrigin> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(items.map((o) => o.toJson()).toList());
      await prefs.setString(_cacheKey, encoded);
    } catch (_) {}
  }

  Future<void> loadOrigins() => _loadFromRemote();

  Future<void> _loadFromRemote() async {
    if (_disposed) return;
    ref.read(plantOriginLoadingProvider.notifier).state = true;
    try {
      final remote = await ref
          .read(plantOriginRepositoryProvider)
          .fetchRemoteOrigins();
      if (_disposed) return;
      if (remote != null && remote.isNotEmpty) {
        _hasServerData = true;
        state = remote;
        await _persistToCache(remote);
      }
    } catch (_) {
    } finally {
      if (!_disposed) {
        ref.read(plantOriginLoadingProvider.notifier).state = false;
      }
    }
  }

  Future<PlantOrigin?> addOrigin({
    required String name,
    String? code,
    int sortOrder = 0,
  }) async {
    try {
      final created = await ref.read(plantOriginRepositoryProvider).createOrigin(
            name: name,
            code: code,
            sortOrder: sortOrder,
          );
      _hasServerData = true;
      final next = [...state.where((o) => o.id != created.id), created];
      state = next;
      await _persistToCache(next);
      return created;
    } catch (_) {
      return null;
    }
  }

  Future<bool> updateOrigin(
    String id, {
    String? name,
    String? code,
    int? sortOrder,
    bool? isActive,
  }) async {
    try {
      final updated = await ref.read(plantOriginRepositoryProvider).updateOrigin(
            id,
            name: name,
            code: code,
            sortOrder: sortOrder,
            isActive: isActive,
          );
      _hasServerData = true;
      final next = state.map((o) => o.id == id ? updated : o).toList();
      state = next;
      await _persistToCache(next);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteOrigin(String id) async {
    try {
      final ok = await ref.read(plantOriginRepositoryProvider).deleteOrigin(id);
      if (ok) {
        _hasServerData = true;
        final next = state.where((o) => o.id != id).toList();
        state = next;
        await _persistToCache(next);
      }
      return ok;
    } catch (_) {
      return false;
    }
  }
}

final plantOriginProvider =
    NotifierProvider<PlantOriginNotifier, List<PlantOrigin>>(PlantOriginNotifier.new);

/// Active plant origins sorted by sortOrder then name
final activePlantOriginsProvider = Provider<List<PlantOrigin>>((ref) {
  final origins = ref.watch(plantOriginProvider);
  final active = origins.where((o) => o.isActive).toList();
  active.sort((a, b) {
    final cmp = a.sortOrder.compareTo(b.sortOrder);
    return cmp != 0 ? cmp : a.name.compareTo(b.name);
  });
  return active;
});

