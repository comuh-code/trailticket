# frozen_string_literal: true

module Trailticket::ServiceLevelConfiguration
  # Time zone the panel shows times in and business_hours are counted in, e.g.
  # "America/Sao_Paulo", or a callable returning one (-> { Admin::TIME_ZONE }).
  # Default: nil (Time.zone as it is).
  attr_accessor :time_zone

  # Service level (SLA). All off by default: without them tickets get no deadline and
  # nothing changes.

  # When the team works, in config.time_zone, e.g.
  # { days: %i[mon tue wed thu fri], opens: "09:00", closes: "18:00" }. One shift per day,
  # the same every day. Needed by sla and triage_target. Default: nil (off).
  attr_accessor :business_hours

  # Days off inside business_hours: a list of dates (Date or "YYYY-MM-DD") or a callable,
  # ->(date) { bool } or ->(date, ticket) { bool } (ticket is nil outside a ticket), e.g.
  # ->(date) { Holidays.on(date, :br).any? } with the holidays gem. Default: nil (none).
  attr_accessor :holidays

  # Deadline per priority, counted in business time from triaged_at and stored in due_at:
  # { "high" => { minutes: 180 }, "normal" => { days: 1 } }. Each value is { minutes: n },
  # { hours: n } or { days: n } (same time of day, n business days later). Priorities left
  # out get no deadline. Needs triage = true and business_hours. Default: nil (off).
  attr_reader :sla

  # Goal for the business time between opening and triage, e.g. { minutes: 30 }, shown on the
  # ticket page as within or over the target. Needs business_hours. Default: nil (off).
  attr_reader :triage_target

  def sla=(hash)
    @sla = hash&.to_h&.to_h { |priority, span| [priority.to_s, sla_span(span)] }&.freeze
  end

  def triage_target=(span)
    @triage_target = span && sla_span(span)
  end

  def zone
    value = time_zone.respond_to?(:call) ? time_zone.call : time_zone
    value ? Time.find_zone!(value) : Time.zone
  end

  private

  def sla_span(span)
    span.is_a?(Hash) ? span.transform_keys(&:to_sym).freeze : span
  end
end
