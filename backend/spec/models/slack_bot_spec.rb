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

    it "権限が member に変えられていても admin に戻す" do
      described_class.issue_token!
      User.find_by!(email_address: SlackBot::EMAIL).update!(role: :member)

      described_class.issue_token!
      expect(User.find_by!(email_address: SlackBot::EMAIL)).to be_admin
    end
  end

  it "発行したトークンで集計の API を呼べる", type: :request do
    token = described_class.issue_token!
    get "/api/admin/stats/members", params: { month: Date.current.strftime("%Y-%m") }, headers: { "Authorization" => "Bearer #{token}" }
    expect(response).to have_http_status(:ok)
  end
end
