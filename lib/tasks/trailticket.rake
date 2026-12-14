# frozen_string_literal: true

namespace :trailticket do
  desc 'Fill due_at (config.sla) on triaged tickets that have none. Safe to run again.'
  task backfill_due_at: :environment do
    count = Trailticket::Ticket.backfill_due_at
    puts "Trailticket: due_at filled on #{count} ticket(s)"
  end
end
