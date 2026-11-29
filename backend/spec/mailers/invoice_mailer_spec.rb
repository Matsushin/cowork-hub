require "rails_helper"

RSpec.describe InvoiceMailer do
  let(:invoice) do
    create(:invoice, month: Date.new(2026, 11, 1), plan_name: "ドロップイン", visit_count: 1, visits_total: 600, total: 600,
                     summary: "11月はドロップインを1回ご利用いただきました。", summary_status: :generated)
  end

  it "確定した金額と内訳、AI のまとめを知らせる" do
    mail = described_class.with(invoice:).issued
    expect(mail.to).to eq [ invoice.user.email_address ]
    expect(mail.subject).to eq "【ee-office】11月のご利用料金が確定しました（600円）"
    body = mail.body.encoded
    expect(body).to include("11月はドロップインを1回ご利用いただきました。", "ドロップイン利用：600円（1回）", "/billing?month=2026-11")
  end

  it "数字が合わなかったまとめは載せない" do
    invoice.update!(summary_status: :rejected)
    expect(described_class.with(invoice:).issued.body.encoded).not_to include("ご利用いただきました。")
  end
end

RSpec.describe ReservedDomainInterceptor do
  it "例示・テスト用のドメインあてには送らない" do
    %w[a@example.com b@sub.example.org c@foo.test d@x.example e@localhost].each do |address|
      expect(described_class.reserved?(address)).to be(true), address
    end
    %w[a@gmail.com b@matsushin.tech c@examples.com].each do |address|
      expect(described_class.reserved?(address)).to be(false), address
    end
  end

  it "宛先がすべて予約されたドメインなら送らない" do
    message = Mail.new(to: "demo@example.com")
    described_class.delivering_email(message)
    expect(message.perform_deliveries).to be false
  end
end
