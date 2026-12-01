# frozen_string_literal: true

module TriageHelpers
  COMUH_MATRIX = {
    'high' => { 'high' => 'high', 'medium' => 'high', 'low' => 'normal' },
    'medium' => { 'high' => 'high', 'medium' => 'normal', 'low' => 'low' },
    'low' => { 'high' => 'normal', 'medium' => 'low', 'low' => 'low' }
  }.freeze

  def use_priority_matrix(default_urgency: 'medium')
    allow(Trailticket.config).to receive_messages(
      triage: true, priorities: %w[high normal low], priority_matrix: COMUH_MATRIX,
      default_urgency: default_urgency
    )
  end
end

RSpec.configure do |config|
  config.include TriageHelpers
end
