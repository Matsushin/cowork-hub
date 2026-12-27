# 0003. ブラウザから Rails の API を直接呼ばない

- 状態：下書き
- 決めた日：2026-11-15（PR #8）。外からの API の呼び出しを止めたのは PR #47
- 関係するもの：`frontend/src/lib/server/api.ts`、`frontend/src/lib/server/session.ts`、`infra/alb.tf`

## 背景

- 最初は、ログインのトークンをブラウザの localStorage に置いていた。画面に悪いスクリプトが入り込む（XSS）と、トークンを盗まれる
- 学習用のサンプルなので、知らない人やボットに API を使わせたくない

## 決めたこと

- データの取得は Server Components、更新は Server Actions で行う。Rails を呼ぶのは Next.js のサーバーだけ
- トークンは httpOnly Cookie に置く（JavaScript から読めない）
- 本番の ALB は、Next.js のサーバーが付けるヘッダー（`X-Internal-Api-Key`）が合う `/api/*` だけを Rails に通す。それ以外は 403

## ほかの案

| 案 | 選ばなかった理由 |
|---|---|
| ブラウザから Rails を直接呼び、トークンは localStorage（前の形） | XSS でトークンを盗まれる |
| API にも Basic 認証をかける | Rails の認証（`Authorization: Bearer`）と同じヘッダーを使うので、ぶつかる |
| WAF で IP を制限する | 月 5ドルから費用がかかる。面談の相手の IP も分からない |
| Cognito で認証する | デモには大げさ |

## 結果

- ブラウザの JavaScript がトークンに触れない。API の入口が1つになり、外から直接使えない
- AI 機能も同じ道を通る。利用者本人のトークンで、Next.js のサーバーが Rails を呼ぶ（[0005](0005_AIには読み取りだけを渡す.md)）
- 引き受けた弱点
  - 画面の表示にも操作にも、必ず Next.js のサーバーを通る
  - Next.js から Rails への通信は、一度 ALB を通る。Service Connect などの内部の通信にするほうが望ましい（PR #8 の補足）
  - スマホアプリや他社のシステムから API を使いたくなったら、別の入口がいる

## 見直すとき

- スマホアプリを作る、または API を外に公開するとき
- Next.js と Rails の間の通信を、VPC の中だけで済ませたくなったとき
