require "rails_helper"

RSpec.describe SlackBot do
  describe ".issue_token!" do
    it "ボット専用の管理者を作り、そのセッションのトークンを返す" do
      token = described_class.issue_token!

      user = User.find_by!(email_address: SlackBot::EMAIL)
      expect(user).to be_admin
      expect(user.name).to eq "Slackボット"
      expect(user.sessions.pluck(:token)).to eq [ token ]
    end

    it "作り直すと、前のトークンは使えなくなる" do
      old = described_class.issue_token!
      new = described_class.issue_token!

      expect(new).not_to eq old
      expect(Session.find_by(token: old)).to be_nil
      expect(User.where(email_address: SlackBot::EMAIL).count).to eq 1
    end

    it "毎回パスワードを作り直す（前のパスワードではログインできない）" do
      described_class.issue_token!
      user = User.find_by!(email_address: SlackBot::EMAIL)
      user.update!(password: "known-password", allow_reserved_email: true)

      described_class.issue_token!
      expect(User.authenticate_by(email_address: SlackBot::EMAIL, password: "known-password")).to be_nil
    end

    it "同じアドレスの管理者でないユーザーがいたら、管理者にせず失敗する" do
      described_class.issue_token!
      User.find_by!(email_address: SlackBot::EMAIL).update!(role: :member)

      expect { described_class.issue_token! }.to raise_error(SlackBot::NotBotUserError)
      expect(User.find_by!(email_address: SlackBot::EMAIL)).to be_member
    end
  end

  it "発行したトークンで集計の API を呼べる", type: :request do
    token = described_class.issue_token!
    get "/api/admin/stats/members", params: { month: Date.current.strftime("%Y-%m") }, headers: { "Authorization" => "Bearer #{token}" }
    expect(response).to have_http_status(:ok)
  end
end
