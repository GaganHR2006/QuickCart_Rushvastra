"""Convert local product photos into the exact 50 WebP paths for `product-images`.

Reads expected object paths from `docs/PRODUCT_IMAGES.md` so the manifest stays
in sync with `supabase/seed.sql`.

Usage:
  python scripts/convert_product_images.py --source <raw_images_dir> --output <out_dir>
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

from PIL import Image, ImageOps

SUPPORTED_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".tiff"}
ROW_PATTERN = re.compile(
    r"^\|\s*\d+\s*\|\s*(?P<name>[^|]+?)\s*\|\s*`(?P<path>[^`]+)`\s*\|$"
)


def load_manifest(docs_path: Path) -> list[tuple[str, str]]:
    """Return list of (product_name, expected_object_path) from PRODUCT_IMAGES.md."""
    entries: list[tuple[str, str]] = []
    for line in docs_path.read_text(encoding="utf-8").splitlines():
        match = ROW_PATTERN.match(line.strip())
        if match:
            entries.append((match.group("name"), match.group("path")))
    if not entries:
        raise ValueError(f"No product image rows found in {docs_path}")
    return entries


def find_source_image(source_dir: Path, object_path: str, product_name: str) -> Path | None:
    """Locate a source image matching nested or flat naming conventions."""
    rel = Path(object_path)
    cat_slug = rel.parts[0]
    prod_slug = rel.parts[1]

    candidates_without_ext = [
        source_dir / cat_slug / prod_slug / "cover",
        source_dir / cat_slug / prod_slug,
        source_dir / prod_slug,
        source_dir / product_name,
        source_dir / product_name.lower().replace(" ", "-"),
    ]

    for base in candidates_without_ext:
        for ext in SUPPORTED_EXTS:
            candidate = base.with_suffix(ext)
            if candidate.is_file():
                return candidate
    return None


def convert_to_webp(src: Path, dst: Path, max_size: int, quality: int) -> None:
    """Convert and optimize `src` to WebP at `dst`."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    with Image.open(src) as img:
        img = ImageOps.exif_transpose(img)
        if img.mode not in ("RGB", "RGBA"):
            img = img.convert("RGBA" if "A" in img.getbands() else "RGB")
        if max_size > 0 and max(img.size) > max_size:
            img.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
        img.save(dst, format="WEBP", quality=quality, method=6)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Convert product images to exact WebP paths for QuickCart Storage."
    )
    parser.add_argument(
        "--source",
        type=Path,
        default=Path("raw_product_images"),
        help="Directory containing source images (nested or flat by slug/name).",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("build/product-images"),
        help="Output directory structured for `product-images` bucket upload.",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=Path("docs/PRODUCT_IMAGES.md"),
        help="Markdown manifest listing expected object paths.",
    )
    parser.add_argument(
        "--max-size",
        type=int,
        default=1024,
        help="Maximum width/height in pixels (0 disables resizing).",
    )
    parser.add_argument(
        "--quality",
        type=int,
        default=85,
        help="WebP encoding quality (1-100).",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Exit with code 1 if any expected image is missing.",
    )
    args = parser.parse_args()

    entries = load_manifest(args.manifest)
    converted = 0
    missing: list[tuple[str, str]] = []

    for product_name, object_path in entries:
        src = find_source_image(args.source, object_path, product_name)
        if src is None:
            missing.append((product_name, object_path))
            continue
        dst = args.output / object_path
        convert_to_webp(src, dst, args.max_size, args.quality)
        converted += 1

    print(f"Manifest entries : {len(entries)}")
    print(f"Converted        : {converted}")
    print(f"Missing          : {len(missing)}")

    if missing:
        print("\nMissing source images:")
        for name, path in missing:
            print(f"  - {name}: {path}")
        if args.strict:
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
