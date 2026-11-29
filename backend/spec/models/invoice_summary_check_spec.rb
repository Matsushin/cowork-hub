require "rails_helper"

RSpec.describe InvoiceSummaryCheck do
  let(:invoice) { create(:invoice, month: Date.new(2026, 11, 1), visit_count: 3, visit_hours: 7.5, reservation_count: 1, reservation_hours: 2) }

  it "拠点ごとの回数（AI に渡した事実）も使ってよい" do
    facts = { drop_in: { locations: { "梅田" => 2, "渋谷" => 1 } }, reservations: { locations: { "渋谷" => 1 } } }
    expect(described_class.ok?("11月はドロップインを3回、梅田が2回と最も多くなりました。", invoice, facts:)).to be true
    expect(described_class.ok?("11月は梅田が5回でした。", invoice, facts:)).to be false
  end

  it "事実の回数・時間・月だけを使った文は通す（全角の数字も）" do
    expect(described_class.ok?("2026年11月は、ドロップインを3回・7.5時間、会議室の予約を1件（2時間）ご利用いただきました。", invoice)).to be true
    expect(described_class.ok?("１１月はドロップインを３回ご利用いただきました。", invoice)).to be true
  end

  it "事実にない数字・お金の言葉・長すぎる文は通さない" do
    expect(described_class.ok?("11月は4回ご利用いただきました。", invoice)).to be false
    expect(described_class.ok?("11月のご利用料金は3,000円でした。", invoice)).to be false
    expect(described_class.ok?("月額プランがお得でおすすめです。", invoice)).to be false
    expect(described_class.ok?("あ" * 151, invoice)).to be false
    expect(described_class.ok?("", invoice)).to be false
  end
end
