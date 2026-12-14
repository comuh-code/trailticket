# frozen_string_literal: true

require 'set'

module Trailticket::BusinessCalendarRules
  DAYS = %i[sun mon tue wed thu fri sat].freeze
  UNITS = { minutes: 60, hours: 3600, days: nil }.freeze
  CLOCK = /\A([01]\d|2[0-3]):([0-5]\d)\z/

  module_function

  def span!(span, name: 'span')
    unit, amount = span.transform_keys(&:to_sym).first if span.is_a?(Hash) && span.size == 1
    return [unit, amount] if UNITS.key?(unit) && amount.is_a?(Integer) && amount.positive?

    raise ArgumentError, "Trailticket: #{name} must be one of { minutes: n }, { hours: n } or " \
                         "{ days: n } with a positive integer (got #{span.inspect})"
  end

  def wdays!(days)
    list = Array(days).map { |day| day.to_s.first(3).downcase.to_sym }
    if list.empty? || (list - DAYS).any?
      raise ArgumentError, "Trailticket: business_hours days must be some of #{DAYS.join(', ')}"
    end

    list.to_set { |day| DAYS.index(day) }
  end

  def clock!(value, name)
    match = CLOCK.match(value.to_s)
    unless match
      raise ArgumentError,
            "Trailticket: business_hours #{name} must be HH:MM (got #{value.inspect})"
    end

    (match[1].to_i * 60) + match[2].to_i
  end

  def holidays!(holidays)
    return holidays if holidays.respond_to?(:call)
    return Set.new if holidays.nil?
    unless holidays.respond_to?(:each)
      raise ArgumentError, 'Trailticket: holidays must be a list of dates or ->(date) { bool }'
    end

    holidays.to_set { |day| day.is_a?(Date) ? day.to_date : Date.iso8601(day.to_s) }
  rescue Date::Error
    raise ArgumentError,
          "Trailticket: holidays has a date that is not YYYY-MM-DD (#{holidays.inspect})"
  end
end
