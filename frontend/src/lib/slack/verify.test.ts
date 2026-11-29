import { createHmac } from "node:crypto";
import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const { isSlackRequest } = await import("./verify");

const secret = "test-signing-secret";
const now = 1_790_000_000_000;
const timestamp = String(now / 1000);
const body = '{"type":"event_callback"}';
const sign = (b: string, ts = timestamp, s = secret) => `v0=${createHmac("sha256", s).update(`v0:${ts}:${b}`).digest("hex")}`;

describe("isSlackRequest", () => {
  it("Signing Secret で作った署名なら通す", () => {
    expect(isSlackRequest({ body, timestamp, signature: sign(body), secret, now })).toBe(true);
  });

  it("本文が書き換えられていたら通さない", () => {
    expect(isSlackRequest({ body: `${body} `, timestamp, signature: sign(body), secret, now })).toBe(false);
  });

  it("別の Secret の署名は通さない", () => {
    expect(isSlackRequest({ body, timestamp, signature: sign(body, timestamp, "other"), secret, now })).toBe(false);
  });

  it("5分より古い（または先の）時刻は通さない（使い回しを防ぐ）", () => {
    const old = String(now / 1000 - 301);
    expect(isSlackRequest({ body, timestamp: old, signature: sign(body, old), secret, now })).toBe(false);
    const future = String(now / 1000 + 301);
    expect(isSlackRequest({ body, timestamp: future, signature: sign(body, future), secret, now })).toBe(false);
  });

  it("ヘッダーがない・形が違うときは通さない", () => {
    expect(isSlackRequest({ body, timestamp: null, signature: sign(body), secret, now })).toBe(false);
    expect(isSlackRequest({ body, timestamp, signature: null, secret, now })).toBe(false);
    expect(isSlackRequest({ body, timestamp: "abc", signature: sign(body, "abc"), secret, now })).toBe(false);
    expect(isSlackRequest({ body, timestamp, signature: "v0=short", secret, now })).toBe(false);
  });
});
