# frozen_string_literal: true

module SlaHelpers
  ZONE = 'America/Sao_Paulo'
  WORKWEEK = { days: %i[mon tue wed thu fri], opens: '09:00', closes: '18:00' }.freeze
  COMUH_SLA = { 'high' => { minutes: 180 }, 'normal' => { days: 1 }, 'low' => { days: 2 } }.freeze

  def use_sla(holidays: ['2026-12-25'], sla: COMUH_SLA, triage_target: { minutes: 30 })
    use_priority_matrix
    allow(Trailticket.config).to receive_messages(
      time_zone: ZONE, business_hours: WORKWEEK, holidays: holidays, sla: sla,
      triage_target: triage_target
    )
  end

  def use_time_tracking(statuses: %w[in_progress], holidays: nil)
    allow(Trailticket.config).to receive_messages(
      time_zone: ZONE, business_hours: WORKWEEK, holidays: holidays,
      time_tracking_statuses: statuses
    )
  end

  def local(text)
    Time.find_zone!(ZONE).parse(text)
  end
end

RSpec.configure do |config|
  config.include SlaHelpers
  config.include ActiveSupport::Testing::TimeHelpers
end
