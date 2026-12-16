# frozen_string_literal: true

module Trailticket::ConfigurationValidation
  # Run after the app boots, so a typo fails early instead of on the first ticket.
  def validate!
    validate_statuses!
    validate_categories!
    validate_priorities!
    validate_triage!
    validate_time_zone!
    validate_sla!
    validate_time_tracking!
    validate_alerts!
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

  def validate_priorities!
    known = Trailticket::Configuration::PRIORITIES
    unless priorities.any? && (priorities - known).empty?
      raise ArgumentError, "Trailticket: priorities must be some of #{known.join(', ')}"
    end
    return if triage || priorities.include?('normal')

    raise ArgumentError, 'Trailticket: priorities must include normal, the default without triage'
  end

  def validate_triage!
    levels = Trailticket::Configuration::LEVELS
    if default_urgency && levels.exclude?(default_urgency)
      raise ArgumentError, "Trailticket: default_urgency must be one of #{levels.join(', ')}"
    end
    return unless priority_matrix
    raise ArgumentError, 'Trailticket: priority_matrix needs triage = true' unless triage

    levels.product(levels).each { |impact, urgency| validate_matrix_cell!(impact, urgency) }
  end

  def validate_matrix_cell!(impact, urgency)
    priority = priority_matrix.dig(impact, urgency)
    return if priorities.include?(priority)

    raise ArgumentError, "Trailticket: priority_matrix[#{impact.inspect}][#{urgency.inspect}] " \
                         "must be one of #{priorities.join(', ')} (got #{priority.inspect})"
  end

  def validate_sla!
    validate_business_hours!
    validate_sla_priorities! if sla
    return unless triage_target

    Trailticket::BusinessCalendar.span!(triage_target, name: 'triage_target')
  end

  def validate_time_tracking!
    return unless time_tracking_statuses

    unknown = time_tracking_statuses - (statuses - final_statuses)
    if time_tracking_statuses.empty? || unknown.any?
      raise ArgumentError, 'Trailticket: time_tracking_statuses must be some of ' \
                           "#{(statuses - final_statuses).join(', ')} (nil to turn it off)"
    end
    return if business_hours

    raise ArgumentError, 'Trailticket: time_tracking_statuses needs business_hours'
  end

  def validate_business_hours!
    if business_hours.nil?
      return unless sla || triage_target

      raise ArgumentError, 'Trailticket: sla and triage_target need business_hours'
    end
    unless business_hours.is_a?(Hash)
      raise ArgumentError, 'Trailticket: business_hours must be { days:, opens:, closes: }'
    end

    Trailticket::BusinessCalendar.from_config(self)
  end

  def validate_sla_priorities!
    raise ArgumentError, 'Trailticket: sla needs triage = true' unless triage

    sla.each do |priority, span|
      unless priorities.include?(priority)
        raise ArgumentError, "Trailticket: sla has #{priority.inspect}, which is not one of " \
                             "the priorities (#{priorities.join(', ')})"
      end
      Trailticket::BusinessCalendar.span!(span, name: "sla[#{priority.inspect}]")
    end
  end

  def validate_time_zone!
    return unless time_zone.is_a?(String) && ActiveSupport::TimeZone[time_zone].nil?

    raise ArgumentError, "Trailticket: unknown time_zone #{time_zone.inspect}"
  end
end
