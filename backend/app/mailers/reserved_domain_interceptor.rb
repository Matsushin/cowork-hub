# 例示・テスト用に予約されたドメイン（example.com など、RFC 2606・6761）あてのメールは送らない
# 本番のデモ会員（@example.com）あてに送ると、宛先がなくて戻ってきて（バウンス）、SES の送信の評価が下がるため
class ReservedDomainInterceptor
  RESERVED = /@([^@]+\.)?(example\.(com|net|org)|[^@]+\.(example|test|invalid|localhost)|localhost)\z/i

  def self.reserved?(address) = address.to_s.match?(RESERVED)

  def self.delivering_email(message)
    message.to = Array(message.to).reject { |a| reserved?(a) }
    message.perform_deliveries = false if message.to.empty?
  end
end
