// Gemini retries for chat-reply and ingest-document. No Deno APIs here, so
// retry_test.ts runs under Node or Deno.

const MAX_ATTEMPTS = 3;

/**
 * How long to wait before calling Gemini again, or null to give up.
 * 500 and 503 mean Gemini is busy. 429 means a per-minute quota is used up,
 * and Gemini says how long to wait.
 */
export function retryDelayMs(
  status: number,
  attempt: number,
  body: string,
  maxWaitMs: number,
): number | null {
  if (attempt >= MAX_ATTEMPTS) return null;
  let wait = 1000 * 2 ** attempt;
  if (status === 429) {
    const seconds = body.match(/retry in ([\d.]+)s/i)?.[1];
    if (seconds) wait = Math.ceil(Number(seconds) * 1000);
  } else if (status !== 500 && status !== 503) {
    return null;
  }
  return wait <= maxWaitMs ? wait : null;
}

/** POSTs to Gemini and retries busy and quota errors; throws on any other error. */
export async function fetchGemini(
  url: string,
  init: RequestInit,
  maxWaitMs: number,
): Promise<Response> {
  for (let attempt = 0;; attempt++) {
    const res = await fetch(url, init);
    if (res.ok) return res;
    const text = await res.text();
    const wait = retryDelayMs(res.status, attempt, text, maxWaitMs);
    if (wait === null) throw new Error(`Gemini ${res.status}: ${text}`);
    await new Promise((resolve) => setTimeout(resolve, wait));
  }
}
