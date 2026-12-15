# frozen_string_literal: true

module Trailticket::Ticket::TimeTracking
  extend ActiveSupport::Concern

  MAX_ADJUSTED_HOURS = 999
  MAX_ADJUSTED_MINUTES = (MAX_ADJUSTED_HOURS * 60) + 59

  included do
    validates :adjusted_minutes,
              numericality: { only_integer: true, greater_than: 0,
                              less_than_or_equal_to: MAX_ADJUSTED_MINUTES },
              allow_nil: true, if: :will_save_change_to_adjusted_minutes?

    after_update :record_time_adjustment, if: :saved_change_to_adjusted_minutes?
  end

  def time_spent_seconds(at = Time.current)
    return unless Trailticket.config.time_tracking_statuses

    calendar = business_calendar
    tracked_periods(at).sum { |from, to| calendar.business_seconds_between(from, to) }
  end

  private

  def record_time_adjustment
    record_event('time_adjusted', *saved_change_to_adjusted_minutes)
  end

  def tracked_periods(at)
    starts = status_starts
    ends = starts.drop(1).map(&:last).push(at)
    starts.zip(ends).filter_map do |(status, from), to|
      [from, to] if Trailticket.config.time_tracking_statuses.include?(status)
    end
  end

  def status_starts
    changes = events.where(action: 'status_changed').map { |event| [event.to, event.created_at] }
    [[self.class.initial_status, created_at], *changes]
  end
end
