# frozen_string_literal: true

class AddTriageMatrixToTrailticketTickets < ActiveRecord::Migration[7.1]
  def change
    add_column :trailticket_tickets, :impact, :string
    add_column :trailticket_tickets, :triaged_at, :datetime
    add_reference :trailticket_tickets, :triaged_by,
                  polymorphic: true, type: foreign_key_type,
                  index: { name: 'idx_trailticket_tickets_on_triaged_by' }
  end

  private

  def primary_key_type
    Rails.configuration.generators.options.dig(:active_record, :primary_key_type) || :primary_key
  end

  def foreign_key_type
    primary_key_type == :uuid ? :uuid : :bigint
  end
end
