// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/addresses/domain/address.dart';
import 'package:quickcart/features/addresses/presentation/address_providers.dart';
import 'package:quickcart/features/products/domain/catalog_repository.dart';
import 'package:quickcart/features/products/domain/product.dart';
import 'package:quickcart/features/products/presentation/catalog_providers.dart';
import 'package:quickcart/features/visual_search/data/supabase_visual_search_repository.dart';
import 'package:quickcart/features/visual_search/data/visual_search_image_processor.dart';
import 'package:quickcart/features/visual_search/domain/visual_search_models.dart';
import 'package:quickcart/features/visual_search/domain/visual_search_repository.dart';
import 'package:quickcart/features/visual_search/presentation/visual_search_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockGoTrueClient extends Mock implements GoTrueClient {}

class FakeUser extends Fake implements User {
  @override
  String get id => 'user-abc';
}

class FakeSupabaseClient extends Fake implements SupabaseClient {
  FakeSupabaseClient(this._auth, http.Client httpClient)
      : _inner = SupabaseClient(
          'https://example.supabase.co',
          'anon-key',
          httpClient: httpClient,
          authOptions: const FlutterAuthClientOptions(
            localStorage: EmptyLocalStorage(),
            autoRefreshToken: false,
          ),
        );

  final GoTrueClient _auth;
  final SupabaseClient _inner;

  @override
  GoTrueClient get auth => _auth;

  @override
  SupabaseStorageClient get storage => _inner.storage;

  @override
  SupabaseQueryBuilder from(String table) => _inner.from(table);
}

class MockVisualSearchRepository extends Mock
    implements VisualSearchRepository {}

class MockCatalogRepository extends Mock implements CatalogRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(const VisualSearchAnswers());
    registerFallbackValue(const CatalogFilter());
  });

  group('VisualSearchImageProcessor', () {
    const processor = VisualSearchImageProcessor();

    test('resizes to <= 1280px, encodes JPEG < 1MB, and strips EXIF/GPS', () {
      final raw = img.Image(width: 2000, height: 1500);
      img.fill(raw, color: img.ColorRgb8(122, 31, 61));
      raw.exif.gpsIfd[2] = [12, 58, 32];
      raw.exif.imageIfd[271] = 'TestCamera';
      final rawJpg = Uint8List.fromList(img.encodeJpg(raw, quality: 95));

      final cleaned = processor.processToCleanJpeg(rawJpg);
      expect(cleaned.length, lessThan(VisualSearchImageProcessor.maxBytes));

      final decoded = img.decodeJpg(cleaned);
      expect(decoded, isNotNull);
      expect(decoded!.width, lessThanOrEqualTo(1280));
      expect(decoded.height, lessThanOrEqualTo(1280));
      expect(decoded.exif.gpsIfd.isEmpty, isTrue);
      expect(decoded.exif.imageIfd.isEmpty, isTrue);
    });

    test('throws ValidationFailure on invalid image bytes', () {
      expect(
        () => processor.processToCleanJpeg(Uint8List.fromList([1, 2, 3, 4])),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('VisualSearchAnswers & category helpers', () {
    test('toFiltersJson includes only non-empty filter fields', () {
      const answers = VisualSearchAnswers(
        categoryId: 'cat-1',
        categorySlug: 'gifts',
        maxPricePaise: 150000,
        size: 'Deluxe',
        note: '  gift wrap  ',
      );
      expect(answers.toFiltersJson(), {
        'category_id': 'cat-1',
        'category_slug': 'gifts',
        'max_price_paise': 150000,
        'size': 'Deluxe',
        'note': 'gift wrap',
      });
    });

    test('sizeOptionsForCategorySlug returns category-specific sizes', () {
      expect(sizeOptionsForCategorySlug('t-shirts'), ['S', 'M', 'L', 'XL']);
      expect(
        sizeOptionsForCategorySlug('footwear-accessories'),
        ['UK 7', 'UK 8', 'UK 9', 'UK 10', 'One Size'],
      );
      expect(
        sizeOptionsForCategorySlug('festival'),
        ['Set of 4', 'Set of 8', 'Gift Box'],
      );
    });
  });

  group('SupabaseVisualSearchRepository', () {
    test('uploads to <uid>/<requestId>.jpg and inserts granted columns only',
        () async {
      final auth = MockGoTrueClient();
      when(() => auth.currentUser).thenReturn(FakeUser());
      when(() => auth.currentSession).thenReturn(null);

      final recordedPaths = <String>[];
      Map<String, dynamic>? insertedBody;

      String? unexpectedRequest;
      final mockHttp = MockClient((request) async {
        recordedPaths.add(request.url.path);
        if (request.url.path.contains('/storage/v1/object/')) {
          return http.Response(
            jsonEncode({'Key': 'visual-search-queries/user-abc/req-1.jpg'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/rest/v1/customer_requests')) {
          final decoded = jsonDecode(request.body);
          insertedBody = (decoded is List ? decoded.first : decoded)
              as Map<String, dynamic>;
          return http.Response(
            '',
            201,
            request: request,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        unexpectedRequest = '${request.method} ${request.url}';
        return http.Response('Not found', 404);
      });

      final client = FakeSupabaseClient(auth, mockHttp);
      final repo = SupabaseVisualSearchRepository(client);
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF]);

      final submission = await repo.submitVisualSearchRequest(
        jpegBytes: bytes,
        answers: const VisualSearchAnswers(categoryId: 'cat-gifts'),
        requestId: 'req-1',
      );

      expect(unexpectedRequest, isNull);
      expect(submission.storagePath, 'user-abc/req-1.jpg');
      expect(
        recordedPaths,
        contains('/storage/v1/object/visual-search-queries/user-abc/req-1.jpg'),
      );
      expect(insertedBody, {
        'user_id': 'user-abc',
        'storage_path': 'user-abc/req-1.jpg',
        'filters': {'category_id': 'cat-gifts'},
      });
    });

    test('throws AuthFailure when unauthenticated', () async {
      final auth = MockGoTrueClient();
      when(() => auth.currentUser).thenReturn(null);
      final client = FakeSupabaseClient(
        auth,
        MockClient((_) async => http.Response('{}', 200)),
      );

      final repo = SupabaseVisualSearchRepository(client);
      expect(
        () => repo.submitVisualSearchRequest(
          jpegBytes: Uint8List.fromList([1, 2, 3]),
          answers: const VisualSearchAnswers(),
        ),
        throwsA(isA<AuthFailure>()),
      );
    });
  });

  group('VisualSearchController', () {
    test('preserves filter answers on upload failure and succeeds on retry',
        () async {
      final mockVisualRepo = MockVisualSearchRepository();
      final mockCatalogRepo = MockCatalogRepository();

      const address = Address(
        id: 'addr-1',
        userId: 'u1',
        label: 'Home',
        recipientName: 'User',
        phone: '+919876543210',
        houseDetails: '1',
        street: 'MG Rd',
        locality: 'MG Rd',
        city: 'Bengaluru',
        state: 'KA',
        postalCode: '560001',
        latitude: 12.9756,
        longitude: 77.6066,
        isDefault: true,
      );

      const store = ServiceableStore(
        storeId: 's1',
        name: 'Hub',
        slug: 'hub',
        city: 'Bengaluru',
        deliveryRadiusMeters: 5000,
        distanceMeters: 300,
      );

      const product = Product(
        id: 'p1',
        categoryId: 'cat-gifts',
        name: 'Premium Gift Hamper',
        slug: 'premium-gift-hamper',
        basePricePaise: 189900,
      );

      var attempts = 0;
      when(
        () => mockVisualRepo.submitVisualSearchRequest(
          jpegBytes: any(named: 'jpegBytes'),
          answers: any(named: 'answers'),
          requestId: any(named: 'requestId'),
        ),
      ).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) {
          throw const NetworkFailure('Upload failed');
        }
        return VisualSearchSubmission(
          requestId: 'req-1',
          storagePath: 'u1/req-1.jpg',
          imageBytes: Uint8List.fromList([1, 2, 3]),
          answers: const VisualSearchAnswers(categoryId: 'cat-gifts'),
        );
      });

      when(
        () => mockCatalogRepo.getServiceableStores(
          latitude: any(named: 'latitude'),
          longitude: any(named: 'longitude'),
        ),
      ).thenAnswer((_) async => [store]);
      when(
        () => mockCatalogRepo.fetchProducts(
          filter: any(named: 'filter'),
          serviceableStoreIds: any(named: 'serviceableStoreIds'),
        ),
      ).thenAnswer((_) async => [product]);

      final container = ProviderContainer(
        overrides: [
          visualSearchRepositoryProvider.overrideWithValue(mockVisualRepo),
          catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
          addressesProvider.overrideWith((_) async => const [address]),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(visualSearchControllerProvider.notifier);
      controller.startWithPhoto(Uint8List.fromList([1, 2, 3]));
      controller.updateAnswers(
        const VisualSearchAnswers(
          categoryId: 'cat-gifts',
          categorySlug: 'gifts',
          size: 'Deluxe',
        ),
      );

      final firstOk = await controller.submitAndFindMatches();
      expect(firstOk, isFalse);
      final failedState = container.read(visualSearchControllerProvider);
      expect(failedState.results.hasError, isTrue);
      expect(failedState.answers.categoryId, 'cat-gifts');
      expect(failedState.answers.size, 'Deluxe');

      final retryOk = await controller.submitAndFindMatches();
      expect(retryOk, isTrue);
      final okState = container.read(visualSearchControllerProvider);
      expect(okState.results.value, hasLength(1));
    });
  });
}
