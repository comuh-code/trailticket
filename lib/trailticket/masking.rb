# frozen_string_literal: true

# Masks sensitive values in URLs and free text. Needs @config.
module Trailticket::Masking
  MASK = '[FILTERED]'
  MAX_URL_LENGTH = 2_048
  USERINFO = %r{((?:\A|[a-z][a-z0-9+.-]{0,20}:)//)[^/?#\s]{1,512}@}i
  # name=value pairs in free text: URL fragments, error messages, stacks.
  PAIR = /(?<![\w\[\].%-])([\w\[\].%-]{1,100})=([^\s&#"'<>)]+)/

  def sensitive?(name)
    return false if name.blank?

    filter.filter(name.to_s => 'x').values.first == MASK
  end

  def clean_url(value)
    url = clean_string(value)[0, MAX_URL_LENGTH].gsub(USERINFO, '\1')
    uri = URI.parse(url)
    uri.query = clean_query(uri.query) if uri.query.present?
    base, fragment = (uri.query.present? ? uri.to_s : url).split('#', 2)
    fragment ? "#{base}##{mask_pairs(fragment)}" : base.to_s
  rescue URI::Error, ArgumentError
    url.sub(/[?#].*\z/m) { |rest| "#{rest[0]}#{MASK}" }
  end

  private

  def clean_query(query)
    params = URI.decode_www_form(query).map { |key, val| [key, sensitive?(key) ? MASK : val] }
    URI.encode_www_form(params)
  end

  def clean_text(value, max)
    mask_pairs(clean_string(value)[0, max + 1].gsub(USERINFO, '\1'))
  end

  def mask_pairs(text)
    text.gsub(PAIR) do |pair|
      name = Regexp.last_match(1)
      sensitive?(name) ? "#{name}=#{MASK}" : pair
    end
  end

  def clean_string(value) = Trailticket::STRIP_NULL_BYTES.call(value.to_s)

  def filter
    @filter ||= begin
      rails = defined?(Rails) && Rails.application ? Rails.application.config.filter_parameters : []
      ActiveSupport::ParameterFilter.new(rails + Array(@config.sensitive_fields), mask: MASK)
    end
  end
end
