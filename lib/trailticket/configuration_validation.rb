# frozen_string_literal: true

module Trailticket::ConfigurationValidation
  # Run after the app boots, so a typo fails early instead of on the first ticket.
  def validate!
    validate_statuses!
    validate_categories!
    self
  end

  private

  def validate_statuses!
    unknown = ([initial_status] + final_statuses) - statuses
    if unknown.any?
      raise ArgumentError,
            "Trailticket: unknown status #{unknown.join(', ')} (statuses: #{statuses.join(', ')})"
    end
    if final_statuses.include?(initial_status)
      raise ArgumentError, 'Trailticket: initial_status cannot be final'
    end
    raise ArgumentError, 'Trailticket: final_statuses cannot be empty' if final_statuses.empty?
  end

  def validate_categories!
    return if categories.nil? || categories.any?

    raise ArgumentError, 'Trailticket: categories cannot be empty (use nil to turn them off)'
  end
end
