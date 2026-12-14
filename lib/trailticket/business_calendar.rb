# frozen_string_literal: true

require 'trailticket/business_calendar_rules'

class Trailticket::BusinessCalendar
  include Trailticket::BusinessCalendarRules

  MAX_LOOKAHEAD = 366

  def self.span!(span, name: 'span')
    Trailticket::BusinessCalendarRules.span!(span, name: name)
  end

  def self.from_config(config, ticket = nil)
    hours = config.business_hours&.to_h&.transform_keys(&:to_sym)
    return unless hours

    holidays = config.holidays
    if holidays.respond_to?(:call)
      hook = holidays
      holidays = ->(date) { Trailticket.run_hook(hook, date, ticket) }
    end
    new(days: hours[:days], opens: hours[:opens], closes: hours[:closes],
        holidays: holidays, time_zone: config.zone)
  end

  def initialize(days:, opens:, closes:, holidays: nil, time_zone: nil)
    @wdays = wdays!(days)
    @opens = clock!(opens, 'opens')
    @closes = clock!(closes, 'closes')
    raise ArgumentError, 'Trailticket: business_hours opens must be before closes' if
      @opens >= @closes

    @holidays = holidays!(holidays)
    @zone = time_zone ? Time.find_zone!(time_zone) : Time.zone
  end

  def advance(time, **span)
    unit, amount = self.class.span!(span)
    return advance_days(time, amount) if unit == :days

    advance_seconds(time, amount * UNITS.fetch(unit))
  end

  def business_seconds_between(from, to)
    current = normalize(from)
    to = to.in_time_zone(@zone)
    total = 0
    while current < to
      total += [closing(current), to].min - current
      current = next_opening(current)
    end
    total.to_i
  end

  def span_seconds(**span)
    unit, amount = self.class.span!(span)
    amount * (UNITS.fetch(unit) || day_seconds)
  end

  def business_day?(date)
    @wdays.include?(date.wday) && !holiday?(date)
  end

  private

  def advance_seconds(time, seconds)
    current = normalize(time)
    while seconds > closing(current) - current
      seconds -= closing(current) - current
      current = next_opening(current)
    end
    current + seconds
  end

  def advance_days(time, days)
    current = normalize(time)
    days.times do
      date = next_business_date(current.to_date)
      current = current.change(year: date.year, month: date.month, day: date.day)
    end
    current
  end

  def normalize(time)
    local = time.in_time_zone(@zone)
    return next_opening(local) unless business_day?(local.to_date) && local < closing(local)

    [local, opening(local)].max
  end

  def next_opening(time)
    opening(next_business_date(time.to_date).in_time_zone(@zone))
  end

  def next_business_date(date)
    MAX_LOOKAHEAD.times do
      date = date.next_day
      return date if business_day?(date)
    end
    raise Trailticket::Error, "Trailticket: no business day in the #{MAX_LOOKAHEAD} days after " \
                              "#{date - MAX_LOOKAHEAD} (check business_hours and holidays)"
  end

  def opening(time) = at_clock(time, @opens)

  def closing(time) = at_clock(time, @closes)

  def at_clock(time, minutes)
    time.change(hour: minutes / 60, min: minutes % 60)
  end

  def day_seconds
    (@closes - @opens) * 60
  end

  def holiday?(date)
    @holidays.respond_to?(:call) ? @holidays.call(date) : @holidays.include?(date)
  end
end
