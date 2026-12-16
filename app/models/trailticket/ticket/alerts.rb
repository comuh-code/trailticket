# frozen_string_literal: true

module Trailticket::Ticket::Alerts
  extend ActiveSupport::Concern

  HOOKS = { 'triage_overdue' => :on_triage_overdue, 'due_soon_alerted' => :on_due_soon }.freeze

  included do
    scope :without_alert, lambda { |action|
      where.not(id: Trailticket::Event.where(action: action).select(:ticket_id))
    }
  end

  class_methods do
    # Runs the hook of every alert that is due and returns how many ran. A hook that fails does
    # not stop the others: its alert is tried again on the next run, and the error is raised at
    # the end.
    def run_alerts
      failures = []
      count = alert_candidates.sum do |action, tickets|
        tickets.find_each.count { |ticket| try_alert(ticket, action, failures) }
      end
      raise failures.first if failures.any?

      count
    end

    private

    def try_alert(ticket, action, failures)
      ticket.run_alert(action)
    rescue StandardError => e
      failures << e
      false
    end

    def alert_candidates
      now = Time.current
      { 'triage_overdue' => active.where(priority: nil),
        'due_soon_alerted' => active.where(due_at: now..) }
        .select { |action, _tickets| Trailticket.config.public_send(HOOKS.fetch(action)) }
        .to_h { |action, tickets| [action, tickets.without_alert(action)] }
    end
  end

  # The row lock keeps two runs at the same time from sending the same alert. The hook runs before
  # the commit, so an alert whose hook fails is not recorded.
  def run_alert(action)
    return false unless alert_due?(action)

    self.class.transaction do
      ticket = self.class.lock.find(id)
      next false if ticket.events.exists?(action: action) || !ticket.alert_due?(action)

      ticket.events.create!(action: action)
      Trailticket.run_hook(Trailticket.config.public_send(HOOKS.fetch(action)), ticket)
      true
    end
  end

  def alert_due?(action, at = Time.current)
    action == 'triage_overdue' ? triage_overdue?(at) : due_within_notice?(at)
  end

  def triage_overdue?(at = Time.current)
    target = Trailticket.config.triage_target
    return false unless target && needs_triage? && !final_status?

    calendar = business_calendar
    calendar.business_seconds_between(created_at, at) >= calendar.span_seconds(**target)
  end

  def due_within_notice?(at = Time.current)
    notice = Trailticket.config.due_soon_notice
    return false unless notice && due_at && due_at > at && !final_status?

    calendar = business_calendar
    calendar.business_seconds_between(at, due_at) <= calendar.span_seconds(**notice)
  end
end
