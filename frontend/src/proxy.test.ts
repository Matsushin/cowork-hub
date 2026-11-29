import { unstable_doesMiddlewareMatch } from "next/experimental/testing/server";
import { describe, expect, it } from "vitest";
import { config } from "./proxy";

const matches = (url: string) => unstable_doesMiddlewareMatch({ config, url });

describe("proxy の対象のパス", () => {
  it("ページは Basic 認証などの対象にする", () => {
    expect(matches("/")).toBe(true);
    expect(matches("/admin/assistant")).toBe(true);
  });

  it("ヘルスチェックと Slack ボットの受け口は対象外（認証情報を送れない）", () => {
    expect(matches("/healthz")).toBe(false);
    expect(matches("/slack/events")).toBe(false);
  });

  it("対象外は完全一致だけ（似た名前のパスまで外さない）", () => {
    expect(matches("/healthz-foo")).toBe(true);
    expect(matches("/slack/events-foo")).toBe(true);
    expect(matches("/slack/events/foo")).toBe(true);
  });
});
