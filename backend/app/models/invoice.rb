# 月次の請求書。締め（MonthlyClose）が作り、作った時点の値を残す（あとで利用や料金が変わっても変えない）
class Invoice < ApplicationRecord
  belongs_to :user

  # AI の「先月のご利用のまとめ」の状態
  #   pending：まだ作っていない／rejected：数字が合わず使わない／failed：作れなかった／skipped：AI を使わない設定
  enum :summary_status, { pending: 0, generated: 1, rejected: 2, failed: 3, skipped: 4 }, prefix: :summary

  # 訂正（reissue!）で古い版は取り消し（voided_at）にして残す。ふだん使うのは有効な版（active）だけ
  scope :active, -> { where(voided_at: nil) }
  scope :for_month, ->(month) { active.where(month: month.beginning_of_month) }

  class NoChange < StandardError; end

  # 金額と利用の内容（訂正で比べる項目）
  SNAPSHOT_FIELDS = %i[plan_name plan_fee visit_count visit_hours visits_total
                       reservation_count reservation_hours reservations_total total].freeze
  USAGE_FIELDS = %i[visit_count visit_hours reservation_count reservation_hours].freeze

  # 締めの時点の請求（MonthlyBill）から作る。同じ会員・同じ月の有効な版がすでにあればそれを返す（何回呼んでも1枚）
  def self.issue!(bill)
    active.find_by(user: bill.user, month: bill.month) || create!(attributes_from(bill))
  rescue ActiveRecord::RecordNotUnique
    active.find_by!(user: bill.user, month: bill.month) # 同時に作られたとき
  end

  def self.attributes_from(bill)
    {
      user: bill.user,
      month: bill.month,
      plan_name: bill.plan&.name,
      plan_fee: bill.plan_fee,
      visit_count: bill.visits.size,
      visit_hours: (bill.visits.sum { |v| v.duration_minutes } / 60.0).round(1),
      visits_total: bill.visits_total,
      reservation_count: bill.reservations.size,
      reservation_hours: bill.reservations.sum(&:duration_hours).round(1),
      reservations_total: bill.reservations_total,
      total: bill.total
    }
  end

  def voided? = voided_at.present?

  # 今の利用・料金で計算し直した値（訂正の前に、確定した値との差を見るため）
  # auto_check_out: false は、呼び出し側で締め忘れの利用をまとめて締めたとき（管理画面の一覧。会員ごとに書き込まない）
  def current_attributes(auto_check_out: true)
    Visit.auto_check_out_overdue!(user.visits) if auto_check_out
    self.class.attributes_from(MonthlyBill.new(user:, month:))
  end

  def differs_from_current?(attrs = current_attributes) = SNAPSHOT_FIELDS.any? { |f| attrs[f] != self[f] }

  # 訂正：今の利用・料金で計算し直した新しい版を出し、この版は取り消しとして残す。会員に訂正のお知らせを送る
  #   - 確定した請求書は書き換えない（いつ・なぜ・いくらからいくらに変えたかを、取り消した版と新しい版で追える）
  #   - 計算し直しても変わらなければ NoChange（訂正しない）
  #   - 同じ請求書を同時に訂正しても、有効な版は DB の一意の制約で1枚だけ
  # @return [Invoice] 新しい版
  def reissue!(reason:, now: Time.current)
    raise ArgumentError, "訂正の理由を入力してください" if reason.blank?

    successor = transaction do
      lock!
      raise NoChange, "取り消した版は訂正できません" if voided?

      attrs = current_attributes
      raise NoChange, "今の利用・料金で計算し直しても変わりません" unless differs_from_current?(attrs)

      update!(voided_at: now, void_reason: reason)
      # 利用の内容が変わっていなければ、AI のまとめはそのまま使える。変わっていれば付けない。
      # まとめを待っている（pending）版は、バッチの結果が古い版の ID で届くので引き継がない
      keep_summary = summary_generated? && USAGE_FIELDS.all? { |f| attrs[f] == self[f] }
      # お知らせ済みの印は、新しい版を作るのと同時に付ける（締めの notifying と重なっても、通常のお知らせを二重に送らない）
      self.class.create!(attrs.merge(
        version: version + 1, reissue_reason: reason, notified_at: now,
        summary: keep_summary ? summary : nil,
        summary_status: keep_summary ? :generated : :skipped
      ))
    end
    InvoiceMailer.with(invoice: successor, previous: self).reissued.deliver_later
    successor
  end

  # AI に渡す事実（金額・個人の情報は渡さない。まとめの文に金額を書かせないため）
  def summary_facts
    visits = user.visits.finished.where(checked_in_at: month.in_time_zone.all_month).includes(:location)
    reservations = user.reservations.confirmed.where(starts_at: month.in_time_zone.all_month).includes(space: :location)
    {
      month: "#{month.year}年#{month.month}月",
      plan: plan_name,
      drop_in: { count: visit_count, hours: visit_hours.to_f, locations: visits.group_by { |v| v.location.name }.transform_values(&:size) },
      reservations: { count: reservation_count, hours: reservation_hours.to_f,
                      locations: reservations.group_by { |r| r.space.location.name }.transform_values(&:size) }
    }
  end
end
