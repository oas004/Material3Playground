#!/usr/bin/env bash
# Create the macOS iconset and .icns file with a squircle mask.
# This script only runs on macOS and requires ImageMagick, bc, and iconutil.
#
# Usage: ./scripts/create_macos_icon.sh [source_image.png]
#
# If no source image is provided, uses src/main/resources/icon-master.png.
# The source image should be at least 1024x1024 pixels for best quality.
#
# The mask retains the existing approximate 22.37% corner-radius ratio.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
RESOURCES_DIR="$PROJECT_ROOT/src/main/resources"
ICONSET_DIR="$RESOURCES_DIR/icon.iconset"
DEFAULT_SOURCE_IMAGE="$RESOURCES_DIR/icon-master.png"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: This script only runs on macOS because it requires iconutil." >&2
    exit 1
fi

require_command() {
    local command_name="$1"
    local install_hint="$2"

    if ! command -v "$command_name" >/dev/null 2>&1; then
        echo "Error: Required command '$command_name' was not found." >&2
        echo "$install_hint" >&2
        exit 1
    fi
}

require_command "magick" "Install ImageMagick with: brew install imagemagick"
require_command "bc" "Install bc with: brew install bc"
require_command "iconutil" "Install iconutil with: xcode-select --install"

SOURCE_IMAGE="${1:-$DEFAULT_SOURCE_IMAGE}"

if [[ ! -f "$SOURCE_IMAGE" ]]; then
    echo "Error: Source image not found: $SOURCE_IMAGE" >&2
    exit 1
fi

# Resolve both paths before generating files. A source inside icon.iconset would
# be overwritten and would degrade on every subsequent run.
SOURCE_IMAGE="$(cd "$(dirname "$SOURCE_IMAGE")" && pwd)/$(basename "$SOURCE_IMAGE")"
ICONSET_DIR="$(cd "$(dirname "$ICONSET_DIR")" && pwd)/$(basename "$ICONSET_DIR")"

if [[ "$SOURCE_IMAGE" == "$ICONSET_DIR/"* ]]; then
    echo "Error: Source image must be outside the generated iconset: $ICONSET_DIR" >&2
    exit 1
fi

image_dimensions="$(magick identify -ping -format "%w %h" "$SOURCE_IMAGE")"
read -r source_width source_height <<< "$image_dimensions"

if [[ ! "$source_width" =~ ^[0-9]+$ || ! "$source_height" =~ ^[0-9]+$ ]]; then
    echo "Error: Could not determine source image dimensions: $SOURCE_IMAGE" >&2
    exit 1
fi

if ((source_width != source_height)); then
    echo "Error: Source image must be square; found ${source_width}x${source_height}." >&2
    exit 1
fi

if ((source_width < 1024)); then
    echo "Warning: A source image of at least 1024x1024 is recommended; found ${source_width}x${source_height}." >&2
fi

echo "Using source image: $SOURCE_IMAGE"

TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT
TEMP_ICONSET_DIR="$TEMP_DIR/icon.iconset"
TEMP_ICNS="$TEMP_DIR/icon.icns"
mkdir -p "$TEMP_ICONSET_DIR"

# Create a rounded mask using the existing 22.37% corner-radius approximation.
create_squircle_mask() {
    local size="$1"
    local output="$2"
    local radius
    radius="$(bc <<< "$size * 0.2237")"

    # Create a rounded rectangle mask
    magick -size "${size}x${size}" xc:none \
        -fill white \
        -draw "roundrectangle 0,0 $((size - 1)),$((size - 1)) $radius,$radius" \
        "$output"
}

# Apply squircle mask to an image
apply_squircle() {
    local input="$1"
    local size="$2"
    local output="$3"

    local mask="$TEMP_DIR/mask_${size}.png"
    create_squircle_mask "$size" "$mask"

    magick "$input" -resize "${size}x${size}" \
        "$mask" -alpha off -compose CopyOpacity -composite \
        "$output"
}

echo "Creating icon sizes..."
ICON_SIZES=(
    "16:icon_16x16.png"
    "32:icon_16x16@2x.png"
    "32:icon_32x32.png"
    "64:icon_32x32@2x.png"
    "128:icon_128x128.png"
    "256:icon_128x128@2x.png"
    "256:icon_256x256.png"
    "512:icon_256x256@2x.png"
    "512:icon_512x512.png"
    "1024:icon_512x512@2x.png"
)

for icon_spec in "${ICON_SIZES[@]}"; do
    size="${icon_spec%%:*}"
    filename="${icon_spec#*:}"
    apply_squircle "$SOURCE_IMAGE" "$size" "$TEMP_ICONSET_DIR/$filename"
done

echo "Converting to .icns..."
iconutil -c icns "$TEMP_ICONSET_DIR" -o "$TEMP_ICNS"

# Publish only after every size and the .icns file were created successfully.
rm -rf "${ICONSET_DIR:?}"
mv "$TEMP_ICONSET_DIR" "$ICONSET_DIR"
mv "$TEMP_ICNS" "$RESOURCES_DIR/icon.icns"

echo "Done! Icon created at: $RESOURCES_DIR/icon.icns"
echo ""
echo "Note: For the best results, provide a source image that is:"
echo "  - At least 1024x1024 pixels"
echo "  - Designed to work with the generated squircle mask"
echo "  - Has appropriate padding from the edges"
