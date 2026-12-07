// No Deno APIs here, so image_test.ts can run under Node.

export const MAX_BYTES = 1024 * 1024;

/** The image type from the file's first bytes, or null when not allowed. */
export function imageType(bytes: Uint8Array): string | null {
  const ascii = (from: number, to: number) =>
    String.fromCharCode(...bytes.subarray(from, to));
  if (ascii(0, 4) === "RIFF" && ascii(8, 12) === "WEBP") return "image/webp";
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return "image/jpeg";
  }
  return null;
}
