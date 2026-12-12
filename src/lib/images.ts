export function getOptimizedImageUrl(
  url: string | undefined | null,
  width = 800,
): string {
  if (!url || typeof url !== "string") return url || "";

  try {
    const imageUrl = new URL(url);
    const safeWidth = Math.max(1, Math.min(2400, Math.round(width)));

    // Only add resize parameters to providers whose image URLs support them.
    // Leave signed storage URLs and unknown hosts completely unchanged.
    if (imageUrl.hostname === "images.unsplash.com") {
      imageUrl.searchParams.set("w", String(safeWidth));
      imageUrl.searchParams.set("auto", "format");
      imageUrl.searchParams.set("fit", "max");
      imageUrl.searchParams.set("q", "80");
    } else if (imageUrl.hostname === "images.pexels.com") {
      imageUrl.searchParams.set("w", String(safeWidth));
      imageUrl.searchParams.set("auto", "compress");
      imageUrl.searchParams.set("cs", "tinysrgb");
    }

    return imageUrl.toString();
  } catch {
    // Relative paths and non-URL values must remain untouched.
    return url;
  }
}
