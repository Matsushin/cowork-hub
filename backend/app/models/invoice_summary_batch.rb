# 請求書ごとの「先月のご利用のまとめ」（短い文）を、Claude のバッチ API（Message Batches）でまとめて作る
#   - 急がない処理なので、料金が半分のバッチ API で送る（ほとんど1時間以内、最長24時間で終わる）
#   - 依頼ごとに custom_id（invoice-<ID>）を付ける。結果は送った順に返らないので、custom_id で請求書に結び付ける
#   - AI に渡すのは利用の事実（回数・時間・拠点）だけ。金額と個人の情報は渡さず、金額は書かせない
# 締め（MonthlyClose）からだけ呼ぶ。テストではこのクラスの代わりに作り物を渡す
class InvoiceSummaryBatch
  MODEL = :"claude-opus-5-5"
  # バッチは通常の半額（100万トークンあたりの米ドル。https://platform.claude.com/docs/en/about-claude/pricing）
  PRICES_PER_MTOK = { input: 2.0, output: 10.0, cache_read: 0.1, cache_write: 2.5 }.freeze

  SYSTEM_PROMPT = <<~PROMPT.freeze
    あなたはコワーキングスペース「ee-office」の会員に、先月のご利用を短く振り返る文を書きます。
    渡された JSON（その月の利用の事実）だけを使って、日本語で、2文以内・100字以内で書いてください。
    - 数字は JSON にある値（回数・時間）だけを使い、計算した数字は書かないでください
    - 金額・料金・割引・おすすめのプランなど、お金や勧誘のことは書かないでください
    - 利用がなかった項目には触れないでください。どちらも0回なら「先月はご利用がありませんでした。」とだけ書いてください
    - 名前や敬称は書かず、「です・ます」で、前置きなしに文だけを返してください
  PROMPT

  Result = Data.define(:status, :text, :usage)

  def initialize(client: nil)
    @client = client
  end

  # API キーがなければ使わない（まとめなしでお知らせを送る）
  def enabled? = @client.present? || ENV["ANTHROPIC_API_KEY"].present?

  # @return [String] バッチの ID
  def submit(invoices)
    batch = client.messages.batches.create(
      requests: invoices.map do |invoice|
        {
          custom_id: "invoice-#{invoice.id}",
          params: {
            model: MODEL,
            max_tokens: 4000,
            output_config: { effort: :low },
            system_: [ { type: "text", text: SYSTEM_PROMPT, cache_control: { type: "ephemeral" } } ],
            messages: [ { role: "user", content: invoice.summary_facts.to_json } ]
          }
        }
      end
    )
    batch.id
  end

  # @return [Symbol] :in_progress / :canceling / :ended
  def status(batch_id) = client.messages.batches.retrieve(batch_id).processing_status.to_sym

  def cancel(batch_id) = client.messages.batches.cancel(batch_id)

  # @return [Hash{Integer => Result}] 請求書の ID ごとの結果
  def results(batch_id)
    client.messages.batches.results_streaming(batch_id).each_with_object({}) do |row, out|
      id = row.custom_id.delete_prefix("invoice-").to_i
      out[id] =
        if row.result.type.to_sym == :succeeded
          message = row.result.message
          text = message.content.select { |b| b.type.to_sym == :text }.map(&:text).join.strip
          # 安全のための判定で断られたら、まとめなし（バッチでは別のモデルへの切り替えは使えない）
          Result.new(status: message.stop_reason.to_sym == :refusal ? :failed : :succeeded, text:, usage: usage_of(message))
        else
          Result.new(status: :failed, text: nil, usage: nil) # errored / canceled / expired
        end
    end
  end

  def self.cost_micro_usd(usage)
    p = PRICES_PER_MTOK
    (p[:input] * usage[:input_tokens] + p[:output] * usage[:output_tokens] +
      p[:cache_read] * usage[:cache_read_input_tokens] + p[:cache_write] * usage[:cache_creation_input_tokens]).round
  end

  private

  # anthropic の gem は締めのときだけ読み込む（Gemfile で require: false。常に読み込むとメモリを約70MB使う）
  def client
    @client ||= begin
      require "anthropic"
      Anthropic::Client.new # ANTHROPIC_API_KEY を読む
    end
  end

  def usage_of(message)
    u = message.usage
    { input_tokens: u.input_tokens.to_i, output_tokens: u.output_tokens.to_i,
      cache_read_input_tokens: u.cache_read_input_tokens.to_i, cache_creation_input_tokens: u.cache_creation_input_tokens.to_i }
  end
end
