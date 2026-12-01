# frozen_string_literal: true

class AddUrgencyToTrailticketTickets < ActiveRecord::Migration[7.1]
  def change
    add_column :trailticket_tickets, :urgency, :string
  end
end
