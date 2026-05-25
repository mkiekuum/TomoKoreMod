from pathlib import Path


def detect_file_type(path) -> str:
    """Detect supported file types with correct priority for double suffixes.

    Returns one of:
      - 'canvas_zs'
      - 'ugctex_zs'
      - 'canvas_raw'
      - 'ugctex_raw'
      - 'image_png'
      - 'image_jpeg'
      - 'image_webp'
      - 'image_bmp'
      - 'image_tiff'
      - 'unsupported'
    """
    path_str = str(path).lower()
    name = Path(path_str).name

    # double-suffix priority
    if name.endswith(".canvas.zs"):
        return "canvas_zs"
    if name.endswith(".ugctex.zs"):
        return "ugctex_zs"

    # raw texture formats
    if name.endswith(".canvas"):
        return "canvas_raw"
    if name.endswith(".ugctex"):
        return "ugctex_raw"

    # image formats
    if name.endswith(".png"):
        return "image_png"
    if name.endswith(".jpg") or name.endswith(".jpeg"):
        return "image_jpeg"
    if name.endswith(".webp"):
        return "image_webp"
    if name.endswith(".bmp"):
        return "image_bmp"
    if name.endswith(".tif") or name.endswith(".tiff"):
        return "image_tiff"

    return "unsupported"
