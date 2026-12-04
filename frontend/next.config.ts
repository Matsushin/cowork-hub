import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  output: "standalone",
  experimental: {
    // AGENTS.md に「Next.js のアップグレードの案内に AI エージェントが従う」旨を書き足させない。
    // 依存の更新は weekly-maintenance.yml とレビューで行う
    agentUpgrade: false,
  },
  // 検索結果に載せない（robots.txt を無視して URL を知ったクローラー向け。app/robots.ts も参照）
  async headers() {
    return [{ source: "/:path*", headers: [{ key: "X-Robots-Tag", value: "noindex, nofollow" }] }];
  },
};

export default nextConfig;
