require "rails_helper"

RSpec.describe Invoice do
  include ActiveSupport::Testing::TimeHelpers
  include ActiveJob::TestHelper

  around { |example| travel_to(Time.zone.local(2026, 12, 5, 10)) { example.run } }

  let(:month) { Date.new(2026, 11, 1) }
  let(:location) { create(:location) }
  let(:user) { create(:user, plan: create(:plan, kind: :drop_in, price: 0)) }

  def visit(day, amount)
    create(:visit, user:, location:, checked_in_at: Time.zone.local(2026, 11, day, 10), checked_out_at: Time.zone.local(2026, 11, day, 12), amount:)
  end

  let!(:invoice) do
    visit(10, 600)
    described_class.issue!(MonthlyBill.new(user:, month:)).tap { |i| i.update!(summary: "11月は1回ご利用いただきました。", summary_status: :generated) }
  end

  describe "#reissue!" do
    it "今の値で新しい版を出し、古い版は理由つきで取り消して残す。会員に訂正のお知らせを送る" do
      visit(20, 900) # 締めの後に見つかった利用（例：記録の修正）
      new_invoice = nil
      expect { new_invoice = invoice.reissue!(reason: "利用の記録の漏れ") }.to have_enqueued_mail(InvoiceMailer, :reissued)

      expect(invoice.reload).to have_attributes(voided_at: Time.current, void_reason: "利用の記録の漏れ", total: 600)
      expect(new_invoice).to have_attributes(version: 2, total: 1500, visit_count: 2, reissue_reason: "利用の記録の漏れ",
                                             notified_at: Time.current, voided_at: nil)
      # 利用の内容が変わったので、AI のまとめは付けない
      expect(new_invoice).to have_attributes(summary: nil, summary_status: "skipped")
      expect(described_class.for_month(month).sole).to eq new_invoice
    end

    it "金額だけが変わり、利用の内容が同じなら、AI のまとめはそのまま使う" do
      invoice.update_columns(total: 999, visits_total: 999) # 締めの時点の計算が違っていたとする
      new_invoice = invoice.reissue!(reason: "料金の計算の誤り")
      expect(new_invoice).to have_attributes(total: 600, summary: "11月は1回ご利用いただきました。", summary_status: "generated")
    end

    it "お知らせ済みの印は新しい版を作るときに付く（締めのお知らせと二重にならない）。まとめを待っている版は引き継がない" do
      invoice.update!(summary: nil, summary_status: :pending)
      visit(20, 900)
      new_invoice = invoice.reissue!(reason: "利用の記録の漏れ")
      expect(described_class.for_month(month).where(notified_at: nil)).to be_empty
      expect(new_invoice.summary_status).to eq "skipped"
    end

    it "計算し直しても変わらなければ訂正しない。理由がなければ訂正しない。取り消した版は訂正できない" do
      expect { invoice.reissue!(reason: "念のため") }.to raise_error(Invoice::NoChange)
      expect { invoice.reissue!(reason: " ") }.to raise_error(ArgumentError)

      visit(20, 900)
      invoice.reissue!(reason: "利用の記録の漏れ")
      expect { invoice.reload.reissue!(reason: "もう一度") }.to raise_error(Invoice::NoChange, /取り消した版/)
      expect(described_class.where(user:, month:).count).to eq 2
    end

    it "有効な版は、DB の制約で会員・月ごとに1枚だけ" do
      duplicate = described_class.new(described_class.attributes_from(MonthlyBill.new(user:, month:)).merge(version: 2))
      expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end
end
