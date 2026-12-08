require "rails_helper"

# Claude のバッチ API に渡す依頼の形と、結果の読み方（SDK の作り物で確かめる。Anthropic には送らない）
RSpec.describe InvoiceSummaryBatch do
  let(:batches) { double("batches") }
  let(:client) { double("client", messages: double("messages", batches:)) }
  let(:invoice) { create(:invoice, user: create(:user, name: "佐藤花子", email_address: "hanako@example.com"), visit_count: 2) }

  it "請求書ごとに custom_id を付け、利用の事実だけを渡す（名前・メールアドレス・金額は渡さない）" do
    expect(batches).to receive(:create) do |requests:|
      expect(requests.size).to eq 1
      request = requests.first
      expect(request[:custom_id]).to eq "invoice-#{invoice.id}"
      expect(request[:params]).to include(model: :"claude-opus-5-5", output_config: { effort: :low })
      content = request[:params][:messages].first[:content]
      expect(JSON.parse(content).dig("drop_in", "count")).to eq 2
      expect(content).not_to include("佐藤", "hanako", "total", "円")
      double(id: "msgbatch_1")
    end
    expect(described_class.new(client:).submit([ invoice ])).to eq "msgbatch_1"
  end

  it "結果を custom_id で請求書に結び付ける（順番は問わない。断られた・失敗したものは failed）" do
    usage = double(input_tokens: 100, output_tokens: 20, cache_read_input_tokens: 50, cache_creation_input_tokens: 0)
    text = double(type: :text, text: " まとめの文 ")
    row = ->(id, type, stop = :end_turn) {
      message = double(content: [ text ], stop_reason: stop, usage:)
      double(custom_id: "invoice-#{id}", result: double(type:, message:))
    }
    allow(batches).to receive(:results_streaming).with("msgbatch_1").and_return([ row.(3, :errored), row.(1, :succeeded), row.(2, :succeeded, :refusal) ])

    results = described_class.new(client:).results("msgbatch_1")
    expect(results[1]).to have_attributes(status: :succeeded, text: "まとめの文")
    expect(results[1].usage).to include(input_tokens: 100, cache_read_input_tokens: 50)
    expect(results[2].status).to eq :failed
    expect(results[3].status).to eq :failed
  end

  it "anthropic の gem は起動時には読み込まない（メモリを約70MB使うため。締めで使うときだけ読み込む）" do
    expect($LOADED_FEATURES.grep(%r{/anthropic-[\d.]+/lib/anthropic\.rb\z})).to be_empty
  end

  it "料金はバッチの料金（通常の半額）で計算する" do
    usage = { input_tokens: 1_000_000, output_tokens: 100_000, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 }
    expect(described_class.cost_micro_usd(usage)).to eq 3_000_000 # 2ドル + 1ドル
  end
end
