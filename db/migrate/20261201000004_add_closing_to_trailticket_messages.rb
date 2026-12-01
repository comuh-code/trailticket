# frozen_string_literal: true

class AddClosingToTrailticketMessages < ActiveRecord::Migration[7.1]
  def change
    add_column :trailticket_messages, :closing, :boolean, default: false, null: false
  end
end
