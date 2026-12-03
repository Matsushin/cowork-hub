# Slack ボット（docs/ai/05_Slackボット.md）が Rails の API を呼ぶときの身元。
# 専用の管理者を1人作り、そのセッションのトークンを Next.js に渡す（SSM の SLACK_BOT_API_TOKEN）。
# ボットが呼ぶのは分析アシスタントの道具（集計の GET）だけ。AI の1日の回数の上限もこの管理者の分になる
module SlackBot
  EMAIL = "slack-bot@ee-office.invalid".freeze # .invalid はメールが届かず、会員登録でも使えないドメイン（User）
  NAME = "Slackボット".freeze

  class NotBotUserError < StandardError; end

  # トークンを発行する。前に発行したトークンは使えなくする（作り直し＝取り替え）
  def self.issue_token!
    User.transaction do
      user = User.lock.find_by(email_address: EMAIL)
      if user
        # 管理者でない（だれかが先に登録した・ボットを止めるために member に戻した）なら、管理者にしない
        raise NotBotUserError, "#{EMAIL} は管理者ではありません。ボットが作ったユーザーか確かめてください" unless user.admin?
      else
        user = User.new(email_address: EMAIL, name: NAME, role: :admin, allow_reserved_email: true)
      end
      # パスワードは毎回作り直す（だれも知らない値にする。ボットはログインしない）
      user.password = SecureRandom.base58(32)
      user.save!
      user.sessions.destroy_all
      user.sessions.create!.token
    end
  end
end
