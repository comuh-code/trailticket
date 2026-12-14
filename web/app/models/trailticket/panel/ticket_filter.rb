# frozen_string_literal: true

class Trailticket::Panel::TicketFilter
  ARCHIVED = %w[only all].freeze
  DUE = %w[overdue].freeze
  SORTS = %w[due].freeze
  ASSIGNEES = %w[me none].freeze

  attr_reader :to_h

  def initialize(params, actor: nil, assignee_keys: [])
    @actor = actor
    @to_h = {
      q: params.fetch(:q, '').to_s.strip.first(200),
      status: params.fetch(:status, nil).presence_in(Trailticket.config.statuses),
      priority: params.fetch(:priority, nil).presence_in(priority_options),
      assignee: params.fetch(:assignee, nil).presence_in(ASSIGNEES + assignee_keys),
      archived: params.fetch(:archived, nil).presence_in(ARCHIVED)
    }.merge(category_filter(params), sla_filter(params))
  end

  def scope
    scope = archive_scope
    scope = search(scope) if to_h[:q].present?
    scope = priority_scope(scope.where(to_h.slice(:status, :category).compact))
    scope = scope.overdue if to_h[:due] == 'overdue'
    to_h[:assignee] ? assignee_scope(scope) : scope
  end

  private

  def priority_options
    Trailticket::Ticket::PRIORITIES + ['none']
  end

  def category_filter(params)
    categories = Trailticket.config.categories
    categories ? { category: params.fetch(:category, nil).presence_in(categories) } : {}
  end

  def sla_filter(params)
    return {} unless Trailticket.config.sla

    { due: params.fetch(:due, nil).presence_in(DUE),
      sort: params.fetch(:sort, nil).presence_in(SORTS) }
  end

  def priority_scope(scope)
    priority = to_h[:priority]
    return scope unless priority

    scope.where(priority: priority == 'none' ? nil : priority)
  end

  def search(scope)
    pattern = "%#{Trailticket::Ticket.sanitize_sql_like(to_h[:q])}%"
    scope.where(Trailticket::Ticket.arel_table[:title].matches(pattern, '\\'))
  end

  def assignee_scope(scope)
    case to_h[:assignee]
    when 'none' then scope.where(assignee_id: nil)
    when 'me' then @actor ? scope.where(assignee: @actor) : scope.none
    else
      type, _, id = to_h[:assignee].rpartition(':')
      scope.where(assignee_type: type, assignee_id: id)
    end
  end

  def archive_scope
    case to_h[:archived]
    when 'only' then Trailticket::Ticket.archived
    when 'all' then Trailticket::Ticket.all
    else Trailticket::Ticket.unarchived
    end
  end
end
