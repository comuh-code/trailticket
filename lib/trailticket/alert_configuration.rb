# frozen_string_literal: true

module Trailticket::AlertConfiguration
  # Alerts, sent by Trailticket::Ticket.run_alerts (or bin/rails trailticket:run_alerts), which
  # your app runs every minute or so. The gem decides when and keeps it to one per ticket; where
  # it goes (Slack, Discord, e-mail...) is up to the hook. All off by default.

  # ->(ticket) {}: an open ticket without a priority went over triage_target.
  # Needs triage = true and triage_target.
  attr_accessor :on_triage_overdue

  # ->(ticket) {}: an open ticket reaches its deadline within due_soon_notice.
  # Needs sla and due_soon_notice.
  attr_accessor :on_due_soon

  # How long before due_at on_due_soon runs, in business time, e.g. { minutes: 60 }.
  # It does not change the panel's "due soon" badge. Default: nil (off).
  attr_reader :due_soon_notice

  def due_soon_notice=(span)
    @due_soon_notice = span && sla_span(span)
  end

  private

  def validate_alerts!
    Trailticket::BusinessCalendar.span!(due_soon_notice, name: 'due_soon_notice') if due_soon_notice
    alert_needs!(:on_triage_overdue, triage && triage_target, 'triage = true and triage_target')
    alert_needs!(:on_due_soon, sla && due_soon_notice, 'sla and due_soon_notice')
  end

  def alert_needs!(hook, met, needs)
    return if met || public_send(hook).nil?

    raise ArgumentError, "Trailticket: #{hook} needs #{needs}"
  end
end
