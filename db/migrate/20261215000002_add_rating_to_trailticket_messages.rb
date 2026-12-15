# frozen_string_literal: true

class AddRatingToTrailticketMessages < ActiveRecord::Migration[7.1]
  def change
    change_table :trailticket_messages, bulk: true do |t|
      t.integer :rating
      t.text :rating_comment
      t.datetime :rated_at
    end
  end
end
