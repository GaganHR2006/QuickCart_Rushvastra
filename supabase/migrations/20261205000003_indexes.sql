-- QuickCart Phase 1: Indexes
-- B-tree, GiST spatial, GIN full-text & trigram, and HNSW vector indexes.
-- Redundant indexes on UNIQUE/PK leading columns are intentionally omitted.

-- addresses
CREATE INDEX idx_addresses_user_id ON public.addresses (user_id);
CREATE UNIQUE INDEX uq_addresses_default_per_user ON public.addresses (user_id) WHERE is_default = true;

-- stores
CREATE INDEX idx_stores_owner_id ON public.stores (owner_id);
CREATE INDEX idx_stores_is_active ON public.stores (is_active);
CREATE INDEX idx_stores_location_gist ON public.stores USING gist (location);

-- categories
CREATE INDEX idx_categories_parent_id ON public.categories (parent_id);
CREATE INDEX idx_categories_active_sort ON public.categories (is_active, sort_order);

-- products (B-tree + FTS GIN + pg_trgm GIN)
CREATE INDEX idx_products_category_active_price ON public.products (category_id, is_active, base_price_paise);
CREATE INDEX idx_products_search_vector_gin ON public.products USING gin (search_vector);
CREATE INDEX idx_products_name_trgm_gin ON public.products USING gin (name extensions.gin_trgm_ops);

-- product_variants
CREATE INDEX idx_product_variants_product_active ON public.product_variants (product_id, is_active);

-- product_images
CREATE INDEX idx_product_images_product_sort ON public.product_images (product_id, sort_order);
CREATE INDEX idx_product_images_variant_id ON public.product_images (variant_id);

-- inventory
CREATE INDEX idx_inventory_product_available ON public.inventory (product_id, is_available);
CREATE INDEX idx_inventory_variant_id ON public.inventory (variant_id);

-- carts
CREATE INDEX idx_carts_store_id ON public.carts (store_id);
CREATE INDEX idx_carts_applied_coupon_id ON public.carts (applied_coupon_id);

-- cart_items
CREATE INDEX idx_cart_items_cart_id ON public.cart_items (cart_id);
CREATE INDEX idx_cart_items_variant_id ON public.cart_items (variant_id);

-- customer_requests
CREATE INDEX idx_customer_requests_user_created ON public.customer_requests (user_id, created_at DESC);

-- image_embeddings (512-dim cosine similarity HNSW)
CREATE INDEX idx_image_embeddings_product_id ON public.image_embeddings (product_id);
CREATE INDEX idx_image_embeddings_hnsw_cosine
  ON public.image_embeddings USING hnsw (embedding extensions.vector_cosine_ops);

-- orders
CREATE INDEX idx_orders_user_created ON public.orders (user_id, created_at DESC);
CREATE INDEX idx_orders_store_status_created ON public.orders (store_id, status, created_at DESC);

-- order_items
CREATE INDEX idx_order_items_order_id ON public.order_items (order_id);
CREATE INDEX idx_order_items_product_id ON public.order_items (product_id);

-- payments
CREATE INDEX idx_payments_order_id ON public.payments (order_id);
CREATE INDEX idx_payments_user_created ON public.payments (user_id, created_at DESC);
CREATE INDEX idx_payments_status ON public.payments (status);

-- order_status_history
CREATE INDEX idx_order_status_history_order_created ON public.order_status_history (order_id, created_at ASC);
