require "rails_helper"

RSpec.describe MonthlyClose do
  include ActiveSupport::Testing::TimeHelpers
  include ActiveJob::TestHelper

  # Claude のバッチ API の代わり。送った請求書を覚え、決めた結果を返す
  class FakeSummarizer
    attr_accessor :state, :texts, :enabled
    attr_reader :submitted, :canceled

    def initialize(enabled: true)
      @enabled = enabled
      @state = :in_progress
      @texts = {}
      @submitted = []
      @canceled = []
    end

    def enabled? = @enabled

    def submit(invoices)
      @submitted << invoices.map(&:id)
      "batch-#{@submitted.size}"
    end

    def status(_id) = @state
    def cancel(id) = @canceled << id

    def results(_id)
      texts.transform_values do |text|
        InvoiceSummaryBatch::Result.new(status: text ? :succeeded : :failed, text:,
                                        usage: { input_tokens: 100, output_tokens: 20, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 })
      end
    end
  end

  let(:month) { Date.new(2026, 11, 1) }
  let(:summarizer) { FakeSummarizer.new }
  let(:location) { create(:location, name: "渋谷") }
  let(:drop_in) { create(:plan, name: "ドロップイン", kind: :drop_in, price: 0) }
  let!(:member) { create(:user, plan: drop_in) }
  let!(:idle) { create(:user, plan: drop_in) } # 利用も請求もない

  around { |example| travel_to(Time.zone.local(2026, 12, 1, 6, 20)) { example.run } }

  before do
    create(:visit, user: member, location:, checked_in_at: Time.zone.local(2026, 11, 10, 10), checked_out_at: Time.zone.local(2026, 11, 10, 12), amount: 600)
    create(:visit, user: member, location:, checked_in_at: Time.zone.local(2026, 10, 30, 10), checked_out_at: Time.zone.local(2026, 10, 30, 11), amount: 300) # 先々月
  end

  def tick = described_class.tick!(month:, summarizer:)

  it "前の月（日本時間）を締める" do
    expect(described_class.default_month(Time.zone.local(2026, 12, 1, 0, 30))).to eq month
  end

  it "請求書を作り、AI のまとめを送って、終わるまでは待つ" do
    outcome = tick
    expect(outcome.status).to eq :summarizing
    invoice = member.invoices.sole
    expect(invoice).to have_attributes(month:, visit_count: 1, visit_hours: 2.0, visits_total: 600, total: 600, summary_status: "pending")
    expect(idle.invoices).to be_empty # 請求も利用もない月は作らない
    expect(summarizer.submitted).to eq [ [ invoice.id ] ]
    expect(BillingRun.sole).to have_attributes(status: "summarizing", ai_batch_id: "batch-1", invoices_count: 1)

    # まだ終わっていない：何もせず待つ（二重に送らない）
    expect(tick.status).to eq :summarizing
    expect(summarizer.submitted.size).to eq 1
  end

  it "バッチが終わったら、数字が合うまとめだけを使い、お知らせを1回だけ送る" do
    tick
    invoice = member.invoices.sole
    summarizer.state = :ended
    summarizer.texts = { invoice.id => "11月は渋谷のドロップインを1回、2時間ご利用いただきました。" }

    expect { tick }.to have_enqueued_mail(InvoiceMailer, :issued).once
    expect(invoice.reload).to have_attributes(summary_status: "generated", notified_at: Time.current)
    expect(BillingRun.sole).to have_attributes(status: "completed", summaries_generated: 1, notified_count: 1,
                                               input_tokens: 100, output_tokens: 20)

    # 完了した月はもう一度流しても何もしない
    expect { expect(tick.status).to eq :completed }.not_to have_enqueued_mail(InvoiceMailer, :issued)
  end

  it "AI が事実にない数字やお金のことを書いたら、まとめを使わない" do
    tick
    invoice = member.invoices.sole
    summarizer.state = :ended
    summarizer.texts = { invoice.id => "11月は3回ご利用いただきました。" }
    tick
    # 文は残すが使わない（画面・メールには出さない）
    expect(invoice.reload).to have_attributes(summary_status: "rejected", summary: "11月は3回ご利用いただきました。")
    expect(BillingRun.sole.summaries_rejected).to eq 1
  end

  it "1日の夜に送ったときも、2日の23:00を過ぎた回（最後の回の前）で待つのをやめる" do
    travel_to Time.zone.local(2026, 12, 1, 22, 20)
    tick
    travel_to Time.zone.local(2026, 12, 2, 22, 20)
    expect(tick.status).to eq :summarizing # まだ待つ
    travel_to Time.zone.local(2026, 12, 2, 23, 20)
    expect { tick }.to have_enqueued_mail(InvoiceMailer, :issued)
    expect(summarizer.canceled).to eq [ "batch-1" ]
  end

  it "期限を過ぎてから手で流したときは、送ってから2時間は待つ" do
    travel_to Time.zone.local(2026, 12, 4, 10, 0)
    tick
    travel_to Time.zone.local(2026, 12, 4, 11, 0)
    expect(tick.status).to eq :summarizing
    travel_to Time.zone.local(2026, 12, 4, 12, 0)
    expect(tick.status).to eq :completed
  end

  it "送ってから25時間たっても終わらなければ、取り消してまとめなしで送る" do
    tick
    travel 26.hours
    expect { tick }.to have_enqueued_mail(InvoiceMailer, :issued)
    expect(summarizer.canceled).to eq [ "batch-1" ]
    expect(member.invoices.sole.summary_status).to eq "failed"
  end

  it "API キーがなければ、AI を使わずにお知らせを送る" do
    summarizer.enabled = false
    expect { expect(tick.status).to eq :completed }.to have_enqueued_mail(InvoiceMailer, :issued)
    expect(member.invoices.sole.summary_status).to eq "skipped"
  end

  it "途中で落ちても、もう一度流せば続きから進み、請求書は増えない" do
    allow(summarizer).to receive(:submit).and_raise(RuntimeError, "API に繋がらない")
    expect { tick }.to raise_error(RuntimeError)
    expect(BillingRun.sole).to have_attributes(status: "summarizing", ai_batch_id: nil)
    expect(BillingRun.sole.last_error).to include "API に繋がらない"

    allow(summarizer).to receive(:submit).and_call_original
    expect { tick }.not_to change(Invoice, :count)
    expect(BillingRun.sole.ai_batch_id).to eq "batch-1"
  end

  it "同じ月の締めがほかで動いていれば、何もしない" do
    # テストでは Active Record の接続が共有されるので、MySQL に直接つないだ別の接続でロックを取る
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    other = Mysql2::Client.new(host: config[:host], port: config[:port], username: config[:username],
                               password: config[:password], database: config[:database])
    other.query("SELECT GET_LOCK('billing_close:2026-11-01', 0)")
    expect(tick.status).to eq :locked
    expect(Invoice.count).to eq 0
  ensure
    other&.query("SELECT RELEASE_LOCK('billing_close:2026-11-01')")
    other&.close
  end
end
