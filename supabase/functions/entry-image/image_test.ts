// node --test supabase/functions/entry-image/image_test.ts
import assert from "node:assert/strict";
import { test } from "node:test";
import { imageType } from "./image.ts";

const bytes = (text: string) => new TextEncoder().encode(text);

test("accepts WebP and JPEG by content", () => {
  assert.equal(imageType(bytes("RIFF1234WEBPVP8 ")), "image/webp");
  assert.equal(imageType(new Uint8Array([0xff, 0xd8, 0xff, 0xe0])), "image/jpeg");
});

test("rejects everything else", () => {
  assert.equal(imageType(bytes("<svg onload=alert(1)>")), null);
  assert.equal(imageType(bytes("RIFF1234WAVEfmt ")), null);
  assert.equal(imageType(new Uint8Array()), null);
});
