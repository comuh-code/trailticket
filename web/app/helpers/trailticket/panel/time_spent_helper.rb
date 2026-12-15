# frozen_string_literal: true

module Trailticket::Panel::TimeSpentHelper
  def time_tracking?
    Trailticket.config.time_tracking_statuses.present?
  end

  def time_spent_hint
    statuses = Trailticket.config.time_tracking_statuses.map { |status| status_label(status) }
    tt('time_spent.hint', statuses: statuses.to_sentence)
  end

  def last_time_adjustment(events)
    events.reverse_each.find { |event| event.action == 'time_adjusted' }
  end

  def adjusted_duration(minutes)
    return Trailticket::Panel::ApplicationHelper::EMPTY unless minutes

    business_duration(minutes * 60)
  end

  def adjusted_durations(event)
    [event.from, event.to].map { |minutes| adjusted_duration(minutes) }
  end
end
