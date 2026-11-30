import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sitepyoe/core/network/api_client.dart';
import 'package:sitepyoe/core/services/auth_service.dart';
import 'package:sitepyoe/domain/models/plant_origin.dart';
import 'package:sitepyoe/data/repositories/plant_origin_repository.dart';
import 'package:sitepyoe/ui/features/settings/view_models/plant_origin_notifier.dart';

class _FlakyOriginApiClient extends ApiClient {
  _FlakyOriginApiClient() : super(authService: AuthService());

  bool shouldFail = false;
  List<Map<String, dynamic>> serverOrigins = const [
    {'id': 'o1', 'name': 'ယိုးဒယား Import', 'code': 'thai_import', 'sort_order': 1, 'is_active': true},
    {'id': 'o2', 'name': 'တရုတ် Import', 'code': 'china_import', 'sort_order': 2, 'is_active': true},
    {'id': 'o3', 'name': 'ပြည်တွင်း', 'code': 'local', 'sort_order': 3, 'is_active': true},
    {'id': 'o4', 'name': 'ဂျပန် Import', 'code': 'japan_import', 'sort_order': 4, 'is_active': true},
  ];

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    Map<String, String>? headers,
    bool suppressErrorToast = false,
  }) async {
    if (shouldFail) {
      throw const SocketException('Simulated transient failure');
    }
    return serverOrigins;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PlantOrigin persistence & failure resilience', () {
    test('failed background loadOrigins does NOT overwrite server origins with 3-item defaults', () async {
      final api = _FlakyOriginApiClient();
      final repo = PlantOriginRepository(apiClient: api);

      final container = ProviderContainer(
        overrides: [
          plantOriginRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(plantOriginProvider.notifier).loadOrigins();
      expect(container.read(plantOriginProvider).length, 4);
      expect(container.read(plantOriginProvider).last.name, 'ဂျပန် Import');

      // Simulate transient network failure during another screen refresh
      api.shouldFail = true;
      await container.read(plantOriginProvider.notifier).loadOrigins();

      // Must keep all 4 origins instead of reverting to 3 kDefaultOrigins
      expect(container.read(plantOriginProvider).length, 4);
      expect(container.read(plantOriginProvider).last.name, 'ဂျပန် Import');
    });

    test('cached origins in SharedPreferences survive cold restart even while offline', () async {
      final api = _FlakyOriginApiClient();
      final repo = PlantOriginRepository(apiClient: api);

      final firstContainer = ProviderContainer(
        overrides: [
          plantOriginRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await firstContainer.read(plantOriginProvider.notifier).loadOrigins();
      expect(firstContainer.read(plantOriginProvider).length, 4);
      firstContainer.dispose();

      // Restart offline: server fetch fails on cold boot
      api.shouldFail = true;
      final secondContainer = ProviderContainer(
        overrides: [
          plantOriginRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(secondContainer.dispose);

      // Mount provider and let _initOrigins microtask restore from SharedPreferences
      secondContainer.read(plantOriginProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final origins = secondContainer.read(activePlantOriginsProvider);
      expect(origins.length, 4);
      expect(origins.map((PlantOrigin o) => o.name).toList(), [
        'ယိုးဒယား Import',
        'တရုတ် Import',
        'ပြည်တွင်း',
        'ဂျပန် Import',
      ]);
    });
  });
}
