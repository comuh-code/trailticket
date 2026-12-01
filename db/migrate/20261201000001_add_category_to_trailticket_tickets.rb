# frozen_string_literal: true

class AddCategoryToTrailticketTickets < ActiveRecord::Migration[7.1]
  def change
    add_column :trailticket_tickets, :category, :string
    add_index :trailticket_tickets, :category
  end
end
