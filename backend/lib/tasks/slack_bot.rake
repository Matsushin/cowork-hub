namespace :slack_bot do
  desc "Slack ボットが Rails の API を呼ぶトークンを発行する（前のトークンは使えなくなる）。docs/ai/05_Slackボット.md"
  task issue_token: :environment do
    # 本番では ECS Exec で実行する（出力が CloudWatch Logs に残らないように。run-task では実行しない）
    puts SlackBot.issue_token!
  end
end
