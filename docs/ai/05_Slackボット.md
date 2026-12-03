# Slack ボット（#ee-office で集計を聞く）

管理画面の分析アシスタント（`/admin/assistant`）を、Slack の #ee-office からも使えるようにする。
運営者が Slack で `@ee-office 先月の売上は？` とメンションすると、スレッドに答えが返る。

## 課題と方針

- これまで本番の数字（会員数など）を見るには、管理画面を開くか、AWS の CLI で本番のコンテナに入って `bin/rails runner` を実行していた
- Slack から聞けるようにするが、**本番で任意のコードを動かす経路は作らない**。分析アシスタントと同じ道具（集計の GET の API）だけを使う
- **個人の情報は答えない**：会員一覧・メールアドレスは Claude にも Slack にも渡さない（一覧は管理画面で見る）
- Claude Tag（Claude in Slack）も検討したが、Team / Enterprise プランが必要で、クラウドの環境から本番の API を呼ぶ経路を別に作る必要がある。既存の分析アシスタントをそのまま使える自作のボットにした

## 仕組み

```
Slack（#ee-office で @メンション）
  ─▶ POST /slack/events（Next.js の Route Handler。Basic 認証の対象外）
       ├ Slack の署名を Signing Secret で確かめる（5分より古いものは受け付けない）
       ├ 決めたチャンネル以外・ボットの発言・Slack の再送には答えない
       └ すぐ 200 を返す（Slack は3秒で再送する）。答えは after() で作る
  ─▶ スレッドに「集計を調べています…」と返信
  ─▶ runAnalyticsAssistant（管理画面と同じ。道具・数字の照らし合わせ・利用記録）
       └ Rails の API は Slack ボット専用の管理者のトークン（SLACK_BOT_API_TOKEN）で GET だけ呼ぶ
  ─▶ 返信を答えに書き換える（主な数字に ✓ 一致／⚠ 照らし合わせられない、使ったデータ）
```

- コード：`frontend/src/app/slack/events/route.ts`（受け口）、`frontend/src/lib/slack/`（署名・返信・答えの組み立て）
- Rails を呼ぶ身元：`backend/app/models/slack_bot.rb`。メールの届かない `slack-bot@ee-office.invalid` の管理者を1人作る
  - `.invalid` のアドレスは、会員登録でもメールアドレスの変更でも使えない（`User`）。だれかが先に登録して、トークンの発行で管理者にされるのを防ぐ
  - トークンを発行するたびにパスワードを作り直す（だれも知らない値。ボットはログインしない）。同じアドレスの管理者でないユーザーがいたら、管理者にせず失敗する
- **回数の上限**：AI の1日の回数の上限（`AI_DAILY_LIMIT`、既定20回）は、この管理者1人分＝チャンネル全体で共有。料金の上限にもなる
- 利用記録（`AiRequest`）は `analytics` の機能として、Slack ボットの管理者の名前で残る（質問の文章と答えは保存しない）
- スレッドの前のやり取りは読まない（1回ごとの質問として答える）
- **夜間停止（20時〜翌3時）のあいだは答えない**（ECS が止まっているため。Slack は数回再送したあと諦める）
- 新しい会員の数（`new_member_count`）には、管理者と同じく Slack ボットの管理者も含まれる（作った月だけ1人増える）

## 準備（最初に一度）

### 1. Slack App を作る

https://api.slack.com/apps の「Create New App」→「From an app manifest」で、ワークスペースを選び、次を貼る（`<ドメイン>` は本番のドメイン）。

```yaml
display_information:
  name: ee-office
  description: ee-office の売上・利用状況・会員数を答えます
features:
  bot_user:
    display_name: ee-office
    always_online: false
oauth_config:
  scopes:
    bot:
      - app_mentions:read
      - chat:write
settings:
  event_subscriptions:
    request_url: https://<ドメイン>/slack/events
    bot_events:
      - app_mention
  org_deploy_enabled: false
  socket_mode_enabled: false
```

- スコープは `app_mentions:read`（メンションを受け取る）と `chat:write`（返信する）だけ。チャンネルの過去の発言は読めない
- Request URL の確認は、手順4で本番に設定を入れてから行う（それまでは「Event Subscriptions」で失敗と表示される）
- 「Install App」でワークスペースにインストールし、**Bot User OAuth Token（xoxb-）** を控える。「Basic Information」の **Signing Secret** も控える
- #ee-office で `/invite @ee-office` を実行し、チャンネルの ID（チャンネル名を右クリック →「リンクをコピー」の末尾の `C...`）を控える

### 2. Rails を呼ぶトークンを作る

本番の backend のコンテナで実行する。**ECS Exec で実行する**（`aws ecs run-task` は出力が CloudWatch Logs に残るので使わない）。

```bash
TASK=$(aws ecs list-tasks --cluster cowork-hub --service-name backend --desired-status RUNNING --query 'taskArns[0]' --output text)
aws ecs execute-command --cluster cowork-hub --task "$TASK" --container backend --interactive --command "./bin/rails slack_bot:issue_token"
```

表示されたトークンを控える。実行し直すと前のトークンは使えなくなる（漏れたときの取り替えもこれで行う）。

### 3. terraform.tfvars に書く

```hcl
slack_bot_channel_id     = "C..."
slack_bot_signing_secret = "..."
slack_bot_token          = "xoxb-..."
slack_bot_api_token      = "..." # 手順2のトークン
```

4つそろったときだけ SSM（SecureString）に置き、frontend のタスクに渡す。1つでも空なら作らない（受け口は 404 を返す）。

### 4. 反映して確かめる

```bash
terraform -chdir=infra apply
```

- Slack App の「Event Subscriptions」で Request URL が Verified になることを確かめる
- #ee-office で `@ee-office 今月の新しい会員は何人？` と聞き、スレッドに答えが返ることを確かめる

## やめるとき

- terraform.tfvars の4つを消して `terraform apply`（受け口は 404 になる）
- Slack App をアンインストールする
- 管理画面の会員一覧で「Slackボット」の権限を member に戻す（ボットのトークンでは集計の API を呼べなくなり〔403〕、`slack_bot:issue_token` も失敗するようになる）
