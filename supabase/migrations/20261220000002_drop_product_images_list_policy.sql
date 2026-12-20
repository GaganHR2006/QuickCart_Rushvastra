-- QuickCart Phase 3: Remove public listing policy on product-images bucket.
-- Because product-images is marked `public = true`, public object URLs
-- (/storage/v1/object/public/product-images/...) remain readable without
-- exposing bucket object listing via a SELECT policy on storage.objects.

DROP POLICY IF EXISTS product_images_objects_select_public ON storage.objects;
