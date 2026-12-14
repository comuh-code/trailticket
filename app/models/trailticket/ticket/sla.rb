# frozen_string_literal: true

module Trailticket::Ticket::Sla
  extend ActiveSupport::Concern

  SOON_FRACTION = 0.25

  included do
    scope :overdue, ->(at = Time.current) { active.where(due_at: ...at) }
    scope :by_due, lambda {
      order(Arel.sql("CASE WHEN #{table_name}.due_at IS NULL THEN 1 ELSE 0 END"), :due_at)
    }

    before_save :set_due_at, if: :due_at_outdated?
  end

  class_methods do
    def backfill_due_at
      return 0 unless Trailticket.config.sla

      scope = where(due_at: nil).where.not(triaged_at: nil)
      scope.where(priority: Trailticket.config.sla.keys).find_each.count do |ticket|
        ticket.update_columns(due_at: ticket.sla_due_at) # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end

  def sla_span
    Trailticket.config.sla&.fetch(priority.to_s, nil)
  end

  def sla_due_at
    span = sla_span
    business_calendar.advance(triaged_at, **span) if span && triaged_at
  end

  def overdue?(at = Time.current)
    due_at.present? && !final_status? && due_at < at
  end

  def due_soon?(at = Time.current)
    span = sla_span
    return false unless span && due_at && !final_status? && !overdue?(at)

    calendar = business_calendar
    calendar.business_seconds_between(at, due_at) <= calendar.span_seconds(**span) * SOON_FRACTION
  end

  def due_met?
    due_at.present? && closed_at.present? && closed_at <= due_at
  end

  def triage_business_seconds
    calendar = business_calendar
    calendar.business_seconds_between(created_at, triaged_at) if calendar && triaged_at
  end

  def triage_on_target?
    target = Trailticket.config.triage_target
    seconds = triage_business_seconds
    seconds <= business_calendar.span_seconds(**target) if target && seconds
  end

  private

  def business_calendar
    Trailticket.business_calendar(self)
  end

  def due_at_outdated?
    Trailticket.config.sla.present? && triaged_at.present? &&
      (will_save_change_to_triaged_at? || will_save_change_to_priority?)
  end

  def set_due_at
    self.due_at = sla_due_at
  end
end
