# frozen_string_literal: true

module Trailticket::Panel::SlaHelper
  def sla?
    Trailticket.config.sla.present?
  end

  def due_badge(ticket)
    return unless sla?

    if ticket.overdue?
      sla_badge('overdue', :clock)
    elsif ticket.due_soon?
      sla_badge('soon', :clock)
    end
  end

  def due_at_label(ticket)
    return tt("sla.#{no_due_state(ticket)}") unless ticket.due_at

    safe_join([time_label(ticket.due_at), due_result_badge(ticket)].compact, ' ')
  end

  def triage_time_label(ticket)
    target = Trailticket.config.triage_target
    calendar = Trailticket.business_calendar(ticket)
    tt(ticket.triage_on_target? ? 'sla.on_target' : 'sla.off_target',
       duration: business_duration(ticket.triage_business_seconds),
       target: business_duration(calendar.span_seconds(**target)))
  end

  def business_duration(seconds)
    hours, minutes = (seconds / 60).divmod(60)
    return tt('sla.minutes', count: minutes) if hours.zero?

    tt('sla.hours_minutes', hours: hours, minutes: minutes.to_s.rjust(2, '0'))
  end

  private

  def due_result_badge(ticket)
    return due_badge(ticket) unless ticket.final_status?

    ticket.due_met? ? sla_badge('met') : sla_badge('missed')
  end

  def sla_badge(kind, icon = nil)
    content_tag(:span, safe_join([(tt_icon(icon) if icon), tt("sla.#{kind}")].compact),
                class: "tt-badge tt-due-#{kind}", data: { tt_due: kind })
  end

  def no_due_state(ticket)
    return ticket.final_status? ? 'closed_untriaged' : 'starts_at_triage' if ticket.needs_triage?
    return 'before_triage' unless ticket.triaged_at
    return 'no_sla' unless ticket.sla_span

    'triaged_before_sla'
  end
end
