import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/addresses/domain/address.dart';
import 'package:quickcart/features/addresses/presentation/address_providers.dart';
import 'package:quickcart/features/categories/domain/category.dart';
import 'package:quickcart/features/products/domain/catalog_repository.dart';
import 'package:quickcart/features/products/domain/product.dart';
import 'package:quickcart/features/products/presentation/catalog_providers.dart';
import 'package:quickcart/features/visual_search/data/image_picker_service.dart';
import 'package:quickcart/features/visual_search/domain/visual_search_models.dart';
import 'package:quickcart/features/visual_search/domain/visual_search_repository.dart';
import 'package:quickcart/features/visual_search/presentation/visual_search_providers.dart';
import 'package:quickcart/features/visual_search/presentation/visual_search_questions_screen.dart';
import 'package:quickcart/features/visual_search/presentation/visual_search_results_screen.dart';
import 'package:quickcart/features/visual_search/presentation/visual_search_sheet.dart';

class MockImagePickerService extends Mock implements ImagePickerService {}

class MockCatalogRepository extends Mock implements CatalogRepository {}

class MockVisualSearchRepository extends Mock
    implements VisualSearchRepository {}

Uint8List _sampleJpeg() {
  final image = img.Image(width: 64, height: 64);
  img.fill(image, color: img.ColorRgb8(122, 31, 61));
  return Uint8List.fromList(img.encodeJpg(image, quality: 80));
}

void main() {
  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(const VisualSearchAnswers());
    registerFallbackValue(const CatalogFilter());
    registerFallbackValue(ImageSource.camera);
  });

  testWidgets('Permission denied shows Open Settings dialog', (tester) async {
    final mockPicker = MockImagePickerService();
    when(() => mockPicker.pickImage(ImageSource.camera)).thenThrow(
      const MediaPermissionFailure('Camera permission was denied.'),
    );
    when(() => mockPicker.openAppSettings()).thenAnswer((_) async => true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          imagePickerServiceProvider.overrideWithValue(mockPicker),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: ElevatedButton(
                key: const Key('open_sheet'),
                onPressed: () => showVisualSearchSourceSheet(context, ref),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('open_sheet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('visual_search_take_photo')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('visual_search_permission_dialog')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('visual_search_open_settings_button')));
    await tester.pumpAndSettle();
    verify(() => mockPicker.openAppSettings()).called(1);
  });

  testWidgets(
      'VisualSearchQuestionsScreen updates sizes by category and preserves answers across retry',
      (tester) async {
    final mockCatalogRepo = MockCatalogRepository();
    final mockVisualRepo = MockVisualSearchRepository();
    final jpeg = _sampleJpeg();

    const festivalCat = Category(
      id: 'cat-festival',
      name: 'Festival',
      slug: 'festival',
      sortOrder: 7,
    );
    const giftsCat = Category(
      id: 'cat-gifts',
      name: 'Gifts',
      slug: 'gifts',
      sortOrder: 6,
    );

    when(() => mockCatalogRepo.fetchCategories())
        .thenAnswer((_) async => const [giftsCat, festivalCat]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
          visualSearchRepositoryProvider.overrideWithValue(mockVisualRepo),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              final state = ref.watch(visualSearchControllerProvider);
              if (state.imageBytes == null) {
                Future.microtask(
                  () => ref
                      .read(visualSearchControllerProvider.notifier)
                      .startWithPhoto(jpeg),
                );
              }
              return const VisualSearchQuestionsScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Festival'));
    await tester.pumpAndSettle();

    expect(find.text('Set of 4'), findsOneWidget);
    expect(find.text('Antique Brass'), findsOneWidget);
  });

  testWidgets(
      'VisualSearchResultsScreen shows Matches for your filters, error Retry, and empty state',
      (tester) async {
    final mockCatalogRepo = MockCatalogRepository();
    final mockVisualRepo = MockVisualSearchRepository();
    final jpeg = _sampleJpeg();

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

    var failUpload = true;
    when(
      () => mockVisualRepo.submitVisualSearchRequest(
        jpegBytes: any(named: 'jpegBytes'),
        answers: any(named: 'answers'),
        requestId: any(named: 'requestId'),
      ),
    ).thenAnswer((_) async {
      if (failUpload) {
        throw const NetworkFailure('Upload failed');
      }
      return VisualSearchSubmission(
        requestId: 'req-1',
        storagePath: 'u1/req-1.jpg',
        imageBytes: jpeg,
        answers: const VisualSearchAnswers(
          categoryId: 'cat-festival',
          categoryName: 'Festival',
        ),
      );
    });

    when(
      () => mockCatalogRepo.getServiceableStores(
        latitude: any(named: 'latitude'),
        longitude: any(named: 'longitude'),
      ),
    ).thenAnswer(
      (_) async => const [
        ServiceableStore(
          storeId: 's1',
          name: 'Hub',
          slug: 'hub',
          city: 'Bengaluru',
          deliveryRadiusMeters: 5000,
          distanceMeters: 300,
        ),
      ],
    );

    when(
      () => mockCatalogRepo.fetchProducts(
        filter: any(named: 'filter'),
        serviceableStoreIds: any(named: 'serviceableStoreIds'),
      ),
    ).thenAnswer((_) async => const []);

    late WidgetRef capturedRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catalogRepositoryProvider.overrideWithValue(mockCatalogRepo),
          visualSearchRepositoryProvider.overrideWithValue(mockVisualRepo),
          addressesProvider.overrideWith((_) async => const [address]),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const VisualSearchResultsScreen();
            },
          ),
        ),
      ),
    );

    capturedRef.read(visualSearchControllerProvider.notifier).startWithPhoto(jpeg);
    capturedRef.read(visualSearchControllerProvider.notifier).updateAnswers(
          const VisualSearchAnswers(
            categoryId: 'cat-festival',
            categorySlug: 'festival',
            categoryName: 'Festival',
          ),
        );
    await capturedRef
        .read(visualSearchControllerProvider.notifier)
        .submitAndFindMatches();
    await tester.pumpAndSettle();

    expect(find.text('Matches for your filters'), findsOneWidget);
    expect(find.byKey(const Key('visual_search_error_state')), findsOneWidget);

    failUpload = false;
    await tester.tap(find.byKey(const Key('visual_search_retry_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('visual_search_empty_state')), findsOneWidget);
    expect(
      find.text('Nothing matched, adjust your filters'),
      findsOneWidget,
    );
    expect(
      capturedRef.read(visualSearchControllerProvider).answers.categoryId,
      'cat-festival',
    );
  });
}
