# frozen_string_literal: true

class Trailticket::Panel::Board
  LIMIT = 50

  Column = Struct.new(:status, :tickets, :shown, :total, :window, keyword_init: true)

  def initialize(scope)
    @scope = scope
  end

  def columns
    Trailticket.config.statuses.map { |status| column(status) }
  end

  private

  def column(status)
    scope = @scope.where(status: status)
    final = Trailticket::Ticket.final_statuses.include?(status)
    days = Trailticket.config.board_closed_days if final
    visible = days ? scope.where(closed_at: days.days.ago..) : scope
    cards = order(visible.includes(:author, :subject, :assignee), status, final).limit(LIMIT)
    Column.new(status: status, window: days, shown: visible.count, total: scope.count,
               tickets: cards.to_a)
  end

  def order(scope, status, final)
    return scope.order(closed_at: :desc, id: :desc) if final

    scope = scope.order(untriaged_first) if triage_queue?(status)
    scope.by_priority.order(:created_at, :id)
  end

  def triage_queue?(status)
    Trailticket.config.triage && status == Trailticket::Ticket.initial_status
  end

  def untriaged_first
    Arel.sql("CASE WHEN #{Trailticket::Ticket.table_name}.priority IS NULL THEN 0 ELSE 1 END")
  end
end
