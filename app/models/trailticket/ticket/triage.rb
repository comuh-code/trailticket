# frozen_string_literal: true

module Trailticket::Ticket::Triage
  extend ActiveSupport::Concern

  included do
    belongs_to :triaged_by, polymorphic: true, optional: true

    validates :impact, inclusion: { in: Trailticket::Configuration::LEVELS }, allow_nil: true
    validates :priority, inclusion: { in: ->(_ticket) { available_priorities } },
                         allow_nil: true, if: :will_save_change_to_priority?
    validate :urgency_for_matrix
    validate :priority_from_matrix

    before_validation :compute_priority, if: :matrix_input_changed?
    before_save :stamp_triage, if: :first_priority?
    after_commit :notify_triaged, on: %i[create update], if: :just_triaged?
    after_rollback { @just_triaged = false }
  end

  class_methods do
    def available_priorities
      Trailticket::Configuration::PRIORITIES & Trailticket.config.priorities
    end
  end

  private

  def matrix
    Trailticket.config.priority_matrix
  end

  def matrix_urgency
    urgency || Trailticket.config.default_urgency
  end

  def matrix_input_changed?
    matrix.present? && impact.present? && (will_save_change_to_impact? ||
                                           will_save_change_to_urgency?)
  end

  def compute_priority
    self.priority = matrix.dig(impact, matrix_urgency) if matrix_urgency
  end

  def urgency_for_matrix
    return unless matrix_input_changed? && matrix_urgency.nil?

    errors.add(:impact, :urgency_required, message: 'needs an urgency to compute the priority')
  end

  def priority_from_matrix
    return unless matrix.present? && will_save_change_to_priority? && !matrix_input_changed?

    errors.add(:priority, :computed, message: 'is computed from the impact and the urgency')
  end

  def first_priority?
    Trailticket.config.triage && triaged_at.nil? && priority.present? &&
      will_save_change_to_priority? && priority_in_database.nil?
  end

  def stamp_triage
    self.triaged_at = Time.current
    self.triaged_by = Trailticket::Current.actor
    @just_triaged = true
  end

  def just_triaged?
    @just_triaged
  end

  def notify_triaged
    @just_triaged = false
    Trailticket.run_hook(Trailticket.config.on_triaged, self, triaged_by)
  end
end
