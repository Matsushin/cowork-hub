# Slack ボット（docs/ai/05_Slackボット.md）が Rails の API を呼ぶときの身元。
# 専用の管理者を1人作り、そのセッションのトークンを Next.js に渡す（SSM の SLACK_BOT_API_TOKEN）。
# ボットが呼ぶのは分析アシスタントの道具（集計の GET）だけ。AI の1日の回数の上限もこの管理者の分になる
module SlackBot
  EMAIL = "slack-bot@ee-office.invalid".freeze # .invalid はメールが届かないドメイン
  NAME = "Slackボット".freeze

  # トークンを発行する。前に発行したトークンは使えなくする（作り直し＝取り替え）
  def self.issue_token!
    User.transaction do
      user = User.find_or_create_by!(email_address: EMAIL) do |u|
        u.name = NAME
        u.password = SecureRandom.base58(32) # ログインには使わない
      end
      user.update!(role: :admin)
      user.sessions.destroy_all
      user.sessions.create!.token
    end
  end
end
