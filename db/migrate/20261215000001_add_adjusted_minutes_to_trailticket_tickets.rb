# frozen_string_literal: true

class AddAdjustedMinutesToTrailticketTickets < ActiveRecord::Migration[7.1]
  def change
    add_column :trailticket_tickets, :adjusted_minutes, :integer
  end
end
