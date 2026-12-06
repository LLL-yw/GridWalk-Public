// Use the rendered aspect ratio: tablet 2x2 cards can be wider than phone 2x4 cards.
export function isWideWidget(width: number, height: number, currentWide: boolean = false): boolean {
  if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
    // Keep the previous layout while the host has not laid out the card yet.
    return currentWide;
  }
  return width / height > 1.5;
}
/** Match the application font cap; explicit vp sizes apply the native scale once. */
export function widgetTextScale(value: number | undefined): number {
  return typeof value === 'number' && Number.isFinite(value) && value > 0 ? Math.min(2, value) : 1;
}

export function widgetTextSize(size: number, scale: number | undefined): string {
  return `${Math.round(size * widgetTextScale(scale) * 100) / 100}vp`;
}

export function widgetHeaderHeight(scale: number): number {
  return Math.ceil(25 * Math.max(1, widgetTextScale(scale)));
}

export function widgetSessionRowHeight(scale: number): number {
  const value = widgetTextScale(scale);
  return value >= 1.3 ? Math.ceil(32 * value + 8) : 32;
}

export function fittedSessionRowHeight(height: number, preferred: number, scale: number): number {
  if (!Number.isFinite(height) || height <= 0) { return preferred; }
  const minimum = 22 * Math.max(1, widgetTextScale(scale));
  const count = Math.max(1, Math.min(Math.floor(height / minimum), Math.ceil(height / preferred)));
  return Math.max(minimum, height / count);
}
