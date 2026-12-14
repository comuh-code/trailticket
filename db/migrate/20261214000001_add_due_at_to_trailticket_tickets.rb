# frozen_string_literal: true

class AddDueAtToTrailticketTickets < ActiveRecord::Migration[7.1]
  def change
    add_column :trailticket_tickets, :due_at, :datetime
    add_index :trailticket_tickets, :due_at
  end
end
