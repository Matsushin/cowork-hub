# 月次の請求の締め（バッチ処理）。設計は docs/batch/README.md
#
# 毎月1日・2日に1時間ごと（EventBridge Scheduler → ECS の単発タスク → bin/rails billing:close）に呼ばれ、
# 1回ごとに、その月の締め（BillingRun）を進められるところまで進める。途中で止まっても、次の回が続きから進める。
#
#   issuing     請求書を作る。対象の会員を少しずつ（find_each）読み、1人ずつ Invoice.issue!（同じ月は1枚だけ）
#   summarizing AI の「先月のご利用のまとめ」を Claude のバッチ API に送り、終わるのを待つ（終わっていなければ、この回はここまで）
#               終わったら結果を custom_id で請求書に結び付け、数字を照らし合わせて通ったものだけ使う
#               送ってから25時間か、定期実行の最後の回の前（2日の23:00）になっても終わらなければ、取り消してまとめなしで先へ進む
#   notifying   お知らせのメールを、まだ送っていない請求書にだけ送る（notified_at で二重に送らない）
#   completed   完了。もう一度呼んでも何もしない
#
# 同じ月の締めが同時に2つ動かないよう、MySQL の名前付きロック（GET_LOCK）を取る。取れなければ何もしない
class MonthlyClose
  SUMMARY_TIMEOUT = 25.hours # バッチ API の最長（24時間）に少し余裕を持たせる
  # 定期実行は2日の23:20が最後。その前の回（23:00 を過ぎた回）で、待つのをやめて先へ進む（3日以降は誰も呼ばないため）
  WINDOW_CLOSES_ON_DAY = 2
  WINDOW_CLOSES_AT_HOUR = 23
  MIN_WAIT = 2.hours # 期限を過ぎてから手で流したときも、送ってから少しは待つ

  Outcome = Data.define(:status, :message)

  # 締めるのは前の月（日本時間）
  def self.default_month(now = Time.current) = (now.to_date << 1).beginning_of_month

  def self.tick!(month: default_month, summarizer: InvoiceSummaryBatch.new, now: Time.current)
    new(month:, summarizer:, now:).tick!
  end

  def initialize(month:, summarizer:, now:)
    @month = month.beginning_of_month
    @summarizer = summarizer
    @now = now
  end

  def tick!
    with_lock do
      run = BillingRun.find_or_create_by!(month: @month)
      return Outcome.new(status: :completed, message: "#{label}の締めは完了しています") if run.completed?

      issue!(run) if run.issuing?
      summarize!(run) if run.summarizing?
      notify!(run) if run.notifying?
      Outcome.new(status: run.status.to_sym, message: describe(run))
    end
  rescue StandardError => e
    BillingRun.find_by(month: @month)&.update_columns(last_error: "#{e.class}: #{e.message}".first(1000), updated_at: Time.current)
    raise
  end

  private

  def label = "#{@month.year}年#{@month.month}月"

  def with_lock
    name = "billing_close:#{@month.iso8601}"
    connection = ActiveRecord::Base.connection
    locked = connection.select_value("SELECT GET_LOCK(#{connection.quote(name)}, 0)").to_i == 1
    return Outcome.new(status: :locked, message: "#{label}の締めは、ほかで実行中です") unless locked

    begin
      yield
    ensure
      connection.select_value("SELECT RELEASE_LOCK(#{connection.quote(name)})")
    end
  end

  # --- 1. 請求書を作る ---
  def issue!(run)
    Visit.auto_check_out_overdue! # 締め忘れの利用も、締めの前に閉店時刻で締める
    target_users.find_each do |user|
      bill = MonthlyBill.new(user:, month: @month)
      next if bill.total.zero? && bill.visits.empty? && bill.reservations.empty? # 請求も利用もない月は作らない

      Invoice.issue!(bill)
    end
    run.update!(status: :summarizing, invoices_count: run.invoices.count)
  end

  # その月にプランを契約していたか、利用・予約があった会員
  def target_users
    range = @month.in_time_zone.all_month
    member_ids = Membership.where(started_on: ..@month.end_of_month)
                           .where("ended_on IS NULL OR ended_on >= ?", @month).select(:user_id)
    User.where(id: member_ids)
        .or(User.where(id: Visit.finished.where(checked_in_at: range).select(:user_id)))
        .or(User.where(id: Reservation.confirmed.where(starts_at: range).select(:user_id)))
  end

  # --- 2. AI のまとめ ---
  def summarize!(run)
    pending = run.invoices.summary_pending
    if !@summarizer.enabled?
      pending.update_all(summary_status: Invoice.summary_statuses[:skipped], updated_at: @now)
      return run.update!(status: :notifying)
    end

    if run.ai_batch_id.blank?
      return run.update!(status: :notifying) if pending.none?

      # 送った ID を先に保存してから進む（ここで落ちても、次の回で二重に送らない）
      batch_id = @summarizer.submit(pending.includes(:user).to_a)
      return run.update!(ai_batch_id: batch_id, ai_batch_submitted_at: @now)
    end

    case @summarizer.status(run.ai_batch_id)
    when :ended
      apply_results!(run, @summarizer.results(run.ai_batch_id))
    else
      return unless @now >= give_up_at(run)

      # 待ちきれない：取り消して、まとめなしで先へ
      @summarizer.cancel(run.ai_batch_id)
      run.invoices.summary_pending.update_all(summary_status: Invoice.summary_statuses[:failed], updated_at: @now)
    end
    run.update!(status: :notifying, **summary_counts(run))
  end

  # まとめを待つのをやめる時刻：送ってから25時間か、定期実行の最後の回の前（2日の23:00）の早い方。
  # ただし期限を過ぎてから手で流したときは、送ってから2時間は待つ
  def give_up_at(run)
    window = (@month.next_month + (WINDOW_CLOSES_ON_DAY - 1).days).in_time_zone.change(hour: WINDOW_CLOSES_AT_HOUR)
    [ run.ai_batch_submitted_at + SUMMARY_TIMEOUT, [ window, run.ai_batch_submitted_at + MIN_WAIT ].max ].min
  end

  def apply_results!(run, results)
    usage = Hash.new(0)
    run.invoices.summary_pending.find_each do |invoice|
      result = results[invoice.id]
      result&.usage&.each { |k, v| usage[k] += v }
      if result.nil? || result.status != :succeeded
        invoice.update!(summary_status: :failed)
      elsif InvoiceSummaryCheck.ok?(result.text, invoice)
        invoice.update!(summary: result.text, summary_status: :generated)
      else
        # 数字やお金の言葉が合わない。文は残すが使わない（画面・メールには出さない。あとで外した理由を見直すため）
        invoice.update!(summary: result.text, summary_status: :rejected)
      end
    end
    run.update!(input_tokens: usage[:input_tokens] + usage[:cache_read_input_tokens] + usage[:cache_creation_input_tokens],
                output_tokens: usage[:output_tokens], cost_micro_usd: InvoiceSummaryBatch.cost_micro_usd(usage))
  end

  def summary_counts(run)
    counts = run.invoices.group(:summary_status).count
    { summaries_generated: counts.fetch("generated", 0), summaries_rejected: counts.fetch("rejected", 0),
      summaries_failed: counts.fetch("failed", 0) }
  end

  # --- 3. お知らせを送る ---
  def notify!(run)
    run.invoices.where(notified_at: nil).includes(:user).find_each do |invoice|
      # 送る処理を登録してから印を付ける（登録の後に落ちると、次の回でもう一度送ることがある。届かないよりよい）
      InvoiceMailer.with(invoice:).issued.deliver_later
      invoice.update!(notified_at: @now)
    end
    run.update!(status: :completed, notified_count: run.invoices.where.not(notified_at: nil).count, completed_at: @now)
  end

  def describe(run)
    case run.status.to_sym
    when :summarizing then "#{label}：請求書 #{run.invoices_count}枚。AI のまとめを待っています（バッチ #{run.ai_batch_id}）"
    when :completed
      "#{label}：完了。請求書 #{run.invoices_count}枚・お知らせ #{run.notified_count}通・" \
        "まとめ #{run.summaries_generated}件（使わなかった #{run.summaries_rejected}件・作れなかった #{run.summaries_failed}件）"
    else "#{label}：#{run.status}"
    end
  end
end
