# AI が書いた「先月のご利用のまとめ」を、請求書の事実と照らし合わせる（通らなければ使わない）
#   - 金額（円）やお金の言葉を書いていない
#   - 文の中の数字が、事実の回数・時間・拠点ごとの回数・月のどれかと一致する（AI が作った数字がない）
#   - 長すぎない
module InvoiceSummaryCheck
  MAX_LENGTH = 150
  MONEY = /円|料金|金額|割引|無料|有料|プラン.*(おすすめ|お得)/

  def self.ok?(text, invoice, facts: invoice.summary_facts)
    return false if text.blank? || text.length > MAX_LENGTH || text.match?(MONEY)

    allowed = allowed_numbers(invoice, facts)
    numbers(text).all? { |n| allowed.include?(n) }
  end

  # AI に渡した事実にある数字：回数・時間・拠点ごとの回数・月・年
  # （2026-11-30：拠点ごとの回数を入れ忘れていて、「梅田が10回」のような正しい文まで外していた）
  def self.allowed_numbers(invoice, facts)
    location_counts = facts.values_at(:drop_in, :reservations).flat_map { |h| h[:locations].values }
    [ invoice.visit_count, invoice.visit_hours, invoice.reservation_count, invoice.reservation_hours,
      invoice.month.month, invoice.month.year, *location_counts ].map { |n| BigDecimal(n.to_s) }.uniq
  end

  def self.numbers(text)
    text.unicode_normalize(:nfkc).scan(/\d+(?:\.\d+)?/).map { |s| BigDecimal(s) }
  end
end
