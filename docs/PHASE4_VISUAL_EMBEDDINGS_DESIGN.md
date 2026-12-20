# Phase 4 Visual Embeddings & Re-Ranking Design (Design Only)

> **Status:** Design for review only — **not implemented** in Phase 4 MVP. No external AI service or Supabase Edge Function is connected in this phase.

---

## 1. `EmbeddingProvider` Interface (Server-Side)

Used inside Supabase Edge Functions and offline indexing scripts (Deno / TypeScript) so the embedding backend can be swapped without changing database or Flutter contracts:

```ts
export interface EmbeddingResult {
  /** 512-dimensional L2-normalized vector matching `image_embeddings.embedding` (`vector(512)`). */
  vector: number[];
  modelName: string;
  modelVersion: string;
}

export interface EmbeddingProvider {
  readonly modelName: string;
  readonly modelVersion: string;

  /** Generates a 512-dim image embedding from raw JPEG/WebP bytes. */
  embedImage(bytes: Uint8Array, mimeType: string): Promise<EmbeddingResult>;
}
```

---

## 2. Server-Side Edge Function Plan (`visual-search-embed`)

- **Trigger / Caller:** Authenticated Flutter client calls `supabase.functions.invoke('visual-search-embed', body: { request_id })` after uploading `<auth.uid()>/<request_id>.jpg` and inserting `customer_requests`.
- **Secrets & Security:**
  - Hosted model API key stored strictly as a Supabase Edge Function secret (`EMBEDDING_API_KEY`) — **never** in Flutter code, `.env`, or Git.
  - Edge Function verifies the caller's JWT (`auth.getUser()`), confirms the `customer_requests` row belongs to `user.id`, and downloads the image from `visual-search-queries` using `service_role`.
  - Query vectors are **transient** (held only in memory during the request, never persisted to the database).
  - Updates `customer_requests` (`status = 'completed' | 'failed'`, `result_count`, `error_message`) using `service_role`.

---

## 3. One-Off Product Image Embedding Script Plan

- **Target Table:** `public.image_embeddings` (`product_id`, `product_image_id`, `embedding vector(512)`, `model_name`, `model_version`), constrained by `uq_image_embeddings_image_model`.
- **Script Flow (`scripts/embed_product_images.ts` or `.py`):**
  1. Read `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` + `EMBEDDING_API_KEY` from local operator environment (never committed).
  2. Query `public.product_images` joined with `public.products` (`is_active = true`).
  3. For each primary image, fetch the WebP from the public `product-images` bucket, call `EmbeddingProvider.embedImage(...)`, validate `vector.length === 512`, and upsert into `public.image_embeddings` with `ON CONFLICT (product_image_id, model_name, model_version) DO UPDATE`.
  4. Verify HNSW index `idx_image_embeddings_hnsw_cosine` (`vector_cosine_ops`) is active.

---

## 4. Re-Ranking with `public.match_product_embeddings()`

1. Edge Function calls `public.match_product_embeddings(p_query_embedding, p_match_count => 50, p_min_similarity => 0.25)`.
2. Edge Function (or Flutter repository) intersects those ranked `(product_id, similarity)` pairs with:
   - the user's Phase 4 question filters (`category_id`, `min_price_paise`, `max_price_paise`, `size`, `color`), and
   - `inventory` availability at `get_serviceable_stores(p_lat, p_lng)`.
3. Products that satisfy both filters and store stock are sorted by descending cosine `similarity` (breaking ties by store availability / popularity). If no items clear `p_min_similarity`, fall back to the filter-only matches while keeping the UI label honest.
