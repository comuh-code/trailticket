# frozen_string_literal: true

class Trailticket::Panel::TimeAdjustment
  MAX_HOURS = Trailticket::Ticket::TimeTracking::MAX_ADJUSTED_HOURS

  attr_reader :hours, :minutes

  def self.from_minutes(total)
    total ? new(*total.divmod(60)) : new(nil, nil)
  end

  def initialize(hours, minutes)
    @hours = hours.to_s.strip
    @minutes = minutes.to_s.strip
  end

  # nil when the fields are not a valid time.
  def total_minutes
    parts = [hours, minutes].map { |value| value.empty? ? 0 : Integer(value, 10, exception: false) }
    return unless parts.all? && parts.first.between?(0, MAX_HOURS) && parts.last.between?(0, 59)

    total = (parts.first * 60) + parts.last
    total if total.positive?
  end
end
