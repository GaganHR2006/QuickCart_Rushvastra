# QuickCart — Product Images (`product-images` Storage Bucket)

Upload product photos to the public `product-images` Supabase Storage bucket using the **exact object paths** below. `SupabaseCatalogRepository` resolves these relative paths via `supabase.storage.from('product-images').getPublicUrl(<object_path>)`.

> **Security note:** The `product-images` bucket is public-read (`SELECT` only for `anon` and `authenticated`) with no client write, update, or delete policies. Never store private or sensitive files in this bucket.

| # | Product Name | Exact Object Path in `product-images` |
| --- | --- | --- |
| 1 | Classic Crew Neck Tee | `t-shirts/classic-crew-neck-tee/cover.webp` |
| 2 | Oversized Drop-Shoulder Tee | `t-shirts/oversized-drop-shoulder-tee/cover.webp` |
| 3 | Pique Polo T-Shirt | `t-shirts/pique-polo-t-shirt/cover.webp` |
| 4 | Striped Henley Tee | `t-shirts/striped-henley-tee/cover.webp` |
| 5 | Graphic Back-Print Tee | `t-shirts/graphic-back-print-tee/cover.webp` |
| 6 | Quick-Dry Active Tee | `t-shirts/quick-dry-active-tee/cover.webp` |
| 7 | Ribbed V-Neck Tee | `t-shirts/ribbed-v-neck-tee/cover.webp` |
| 8 | Longline Waffle Tee | `t-shirts/longline-waffle-tee/cover.webp` |
| 9 | Oxford Button-Down Shirt | `shirts/oxford-button-down-shirt/cover.webp` |
| 10 | Pure Linen Mandarin Shirt | `shirts/pure-linen-mandarin-shirt/cover.webp` |
| 11 | Checked Flannel Overshirt | `shirts/checked-flannel-overshirt/cover.webp` |
| 12 | Poplin Formal Shirt | `shirts/poplin-formal-shirt/cover.webp` |
| 13 | Chambray Work Shirt | `shirts/chambray-work-shirt/cover.webp` |
| 14 | Camp Collar Resort Shirt | `shirts/camp-collar-resort-shirt/cover.webp` |
| 15 | Stretch Twill Shirt | `shirts/stretch-twill-shirt/cover.webp` |
| 16 | Denim Snap Shirt | `shirts/denim-snap-shirt/cover.webp` |
| 17 | Cotton Straight Kurta | `kurtas-ethnic/cotton-straight-kurta/cover.webp` |
| 18 | Chikankari Festive Kurta | `kurtas-ethnic/chikankari-festive-kurta/cover.webp` |
| 19 | Linen Short Kurta | `kurtas-ethnic/linen-short-kurta/cover.webp` |
| 20 | Nehru Jacket Textured | `kurtas-ethnic/nehru-jacket-textured/cover.webp` |
| 21 | Pathani Cotton Set | `kurtas-ethnic/pathani-cotton-set/cover.webp` |
| 22 | Printed Anarkali Kurta | `kurtas-ethnic/printed-anarkali-kurta/cover.webp` |
| 23 | Slub Cotton Asymmetric Kurta | `kurtas-ethnic/slub-cotton-asymmetric-kurta/cover.webp` |
| 24 | Cotton Churidar Pyjama | `kurtas-ethnic/cotton-churidar-pyjama/cover.webp` |
| 25 | Slim Tapered Indigo Jeans | `denim-trousers/slim-tapered-indigo-jeans/cover.webp` |
| 26 | Relaxed Straight Jeans | `denim-trousers/relaxed-straight-jeans/cover.webp` |
| 27 | Stretch Cotton Chinos | `denim-trousers/stretch-cotton-chinos/cover.webp` |
| 28 | Utility Cargo Trousers | `denim-trousers/utility-cargo-trousers/cover.webp` |
| 29 | Pleated Linen Trousers | `denim-trousers/pleated-linen-trousers/cover.webp` |
| 30 | Fleece Track Joggers | `denim-trousers/fleece-track-joggers/cover.webp` |
| 31 | Charcoal Formal Trousers | `denim-trousers/charcoal-formal-trousers/cover.webp` |
| 32 | Corduroy Straight Pants | `denim-trousers/corduroy-straight-pants/cover.webp` |
| 33 | Minimalist White Sneakers | `footwear-accessories/minimalist-white-sneakers/cover.webp` |
| 34 | Canvas Slip-On Loafers | `footwear-accessories/canvas-slip-on-loafers/cover.webp` |
| 35 | Knit Running Shoes | `footwear-accessories/knit-running-shoes/cover.webp` |
| 36 | Kolhapuri Leather Sandals | `footwear-accessories/kolhapuri-leather-sandals/cover.webp` |
| 37 | Reversible Leather Belt | `footwear-accessories/reversible-leather-belt/cover.webp` |
| 38 | Cotton Twill Baseball Cap | `footwear-accessories/cotton-twill-baseball-cap/cover.webp` |
| 39 | Ankle Cotton Socks Pack | `footwear-accessories/ankle-cotton-socks-pack/cover.webp` |
| 40 | Canvas Everyday Tote Bag | `footwear-accessories/canvas-everyday-tote-bag/cover.webp` |
| 41 | Premium Gift Hamper | `gifts/premium-gift-hamper/cover.webp` |
| 42 | Plush Teddy Bear | `gifts/plush-teddy-bear/cover.webp` |
| 43 | Ceramic Mug Gift Set | `gifts/ceramic-mug-gift-set/cover.webp` |
| 44 | Scented Candle Duo | `gifts/scented-candle-duo/cover.webp` |
| 45 | Desk Photo Frame | `gifts/desk-photo-frame/cover.webp` |
| 46 | Brass Lotus Diya Set | `festival/brass-lotus-diya-set/cover.webp` |
| 47 | LED Decorative Lights | `festival/led-decorative-lights/cover.webp` |
| 48 | Festive Toran | `festival/festive-toran/cover.webp` |
| 49 | Rangoli Stencil Kit | `festival/rangoli-stencil-kit/cover.webp` |
| 50 | Puja Thali Set | `festival/puja-thali-set/cover.webp` |
