require "rails_helper"

RSpec.describe "管理者：月次の請求の締め", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ActiveJob::TestHelper

  around { |example| travel_to(Time.zone.local(2026, 12, 5, 10)) { example.run } }

  let(:admin) { create(:user, :admin) }
  let(:member) { create(:user, name: "佐藤花子", plan: create(:plan, kind: :drop_in, price: 0)) }
  let(:location) { create(:location) }
  let(:month) { Date.new(2026, 11, 1) }

  def visit(day, amount)
    create(:visit, user: member, location:, checked_in_at: Time.zone.local(2026, 11, day, 10),
                   checked_out_at: Time.zone.local(2026, 11, day, 12), amount:)
  end

  let!(:invoice) do
    visit(10, 600)
    BillingRun.create!(month:, status: :completed, invoices_count: 1, notified_count: 1, cost_micro_usd: 2000)
    Invoice.issue!(MonthlyBill.new(user: member, month:))
  end

  it "締めの一覧を新しい月から返す" do
    BillingRun.create!(month: Date.new(2026, 10, 1), status: :completed)
    get "/api/admin/billing_runs", headers: auth_headers(admin)
    expect(json.map { |r| r["month"] }).to eq %w[2026-11 2026-10]
    expect(json.first).to include("status" => "completed", "invoices_count" => 1, "cost_micro_usd" => 2000)
  end

  it "月ごとに、有効な請求書と今の値との差、取り消した版を返す" do
    visit(20, 900) # 締めの後に増えた利用
    get "/api/admin/billing_runs/2026-11", headers: auth_headers(admin)
    row = json["invoices"].sole
    expect(row).to include("id" => invoice.id, "total" => 600, "current_total" => 1500, "differs" => true, "version" => 1)
    expect(row["user"]).to eq("id" => member.id, "name" => "佐藤花子")
    expect(json["voided_invoices"]).to eq []
  end

  it "請求書を訂正すると新しい版を返し、一覧では古い版が取り消しに回る" do
    visit(20, 900)
    post "/api/admin/invoices/#{invoice.id}/reissue", params: { invoice: { reason: "利用の記録の漏れ" } },
                                                      headers: auth_headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(json).to include("version" => 2, "total" => 1500, "reissue_reason" => "利用の記録の漏れ")

    get "/api/admin/billing_runs/2026-11", headers: auth_headers(admin)
    expect(json["invoices"].sole).to include("version" => 2, "differs" => false)
    expect(json["voided_invoices"].sole).to include("version" => 1, "void_reason" => "利用の記録の漏れ")
  end

  it "変わっていない・理由がない訂正は422" do
    post "/api/admin/invoices/#{invoice.id}/reissue", params: { invoice: { reason: "念のため" } }, headers: auth_headers(admin), as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(json["error"]).to include "変わりません"
    visit(20, 900)
    post "/api/admin/invoices/#{invoice.id}/reissue", params: { invoice: { reason: "" } }, headers: auth_headers(admin), as: :json
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "締めを進める処理を非同期で受け付ける。今月より後は締められない" do
    expect {
      post "/api/admin/billing_runs/2026-11/advance", headers: auth_headers(admin)
    }.to have_enqueued_job(BillingCloseJob).with("2026-11-01")
    expect(response).to have_http_status(:accepted)

    post "/api/admin/billing_runs/2026-12/advance", headers: auth_headers(admin)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "一般会員は403" do
    get "/api/admin/billing_runs", headers: auth_headers(member)
    expect(response).to have_http_status(:forbidden)
    post "/api/admin/invoices/#{invoice.id}/reissue", params: { invoice: { reason: "x" } }, headers: auth_headers(member), as: :json
    expect(response).to have_http_status(:forbidden)
  end

  it "会員の請求の画面は、訂正した後は新しい版を返す" do
    visit(20, 900)
    invoice.reissue!(reason: "利用の記録の漏れ")
    get "/api/billing", params: { month: "2026-11" }, headers: auth_headers(member)
    expect(json["invoice"]).to include("total" => 1500, "version" => 2, "reissue_reason" => "利用の記録の漏れ")
  end
end
