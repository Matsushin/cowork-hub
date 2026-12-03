# 本番だけ、予約されたドメイン（example.com など）あてのメールを送らない（app/mailers/reserved_domain_interceptor.rb）
Rails.application.config.after_initialize do
  ActionMailer::Base.register_interceptor(ReservedDomainInterceptor) if Rails.env.production?
end
