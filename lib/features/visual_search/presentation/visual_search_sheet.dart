import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import 'visual_search_providers.dart';

/// Opens the Visual Search camera/gallery bottom sheet and routes to the
/// question flow once a photo is selected and cleaned.
Future<void> showVisualSearchSourceSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Row(
                  children: [
                    Text(
                      'Visual Search',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              ListTile(
                key: const Key('visual_search_take_photo'),
                leading: const Icon(
                  Icons.camera_alt_outlined,
                  color: AppColors.primary,
                ),
                title: const Text('Take photo'),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
              ListTile(
                key: const Key('visual_search_choose_gallery'),
                leading: const Icon(
                  Icons.photo_library_outlined,
                  color: AppColors.primary,
                ),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
    },
  );

  if (source == null || !context.mounted) return;

  try {
    final picker = ref.read(imagePickerServiceProvider);
    final rawBytes = await picker.pickImage(source);
    if (rawBytes == null || !context.mounted) return;

    final processor = ref.read(visualSearchImageProcessorProvider);
    final cleanJpeg = processor.processToCleanJpeg(rawBytes);

    ref.read(visualSearchControllerProvider.notifier).startWithPhoto(cleanJpeg);
    if (context.mounted) {
      context.push(AppRoutes.visualSearchQuestions);
    }
  } on MediaPermissionFailure catch (e) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('visual_search_permission_dialog'),
        title: const Text('Permission Required'),
        content: Text(e.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const Key('visual_search_open_settings_button'),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await ref.read(imagePickerServiceProvider).openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  } on AppException catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(e.message)),
    );
  }
}
