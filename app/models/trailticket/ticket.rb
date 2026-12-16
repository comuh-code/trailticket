# frozen_string_literal: true

class Trailticket::Ticket < Trailticket::ApplicationRecord
  include Trailticket::LimitedBody
  include Archiving
  include History
  include Triage
  include Sla
  include Closing
  include TimeTracking
  include Alerts

  STATUSES = Trailticket::Configuration::DEFAULT_STATUSES
  PRIORITIES = Trailticket::Configuration::PRIORITIES
  LEVELS = Trailticket::Configuration::LEVELS

  belongs_to :author, polymorphic: true
  belongs_to :assignee, polymorphic: true, optional: true
  belongs_to :closed_by, polymorphic: true, optional: true
  belongs_to :subject, polymorphic: true, optional: true

  has_many :messages, -> { order(:created_at) }, dependent: :destroy, inverse_of: :ticket

  has_one_attached :screenshot if respond_to?(:has_one_attached)

  attribute :context, :json, default: -> { {} }

  attribute :status, :string, default: -> { Trailticket.config.initial_status }
  enum :priority, PRIORITIES.index_with(&:itself),
       prefix: true, validate: { allow_nil: true },
       default: -> { Trailticket.config.triage ? nil : 'normal' }

  validates :title, presence: true, length: { maximum: 200 }
  normalizes :title, with: Trailticket::STRIP_NULL_BYTES
  validates :status, inclusion: { in: ->(_ticket) { Trailticket.config.statuses } }
  validates :suggested_priority, inclusion: { in: PRIORITIES }, allow_nil: true
  validates :category, inclusion: { in: ->(_ticket) { Array(Trailticket.config.categories) } },
                       allow_nil: true, if: :will_save_change_to_category?
  validates :urgency, inclusion: { in: LEVELS }, allow_nil: true
  validate :prioritized_before_leaving_triage

  scope :active, -> { where.not(status: final_statuses) }
  scope :by_priority, lambda {
    ranks = PRIORITIES.reverse.each_with_index.map { |name, rank| "WHEN '#{name}' THEN #{rank}" }
    order(Arel.sql("CASE #{table_name}.priority #{ranks.join(' ')} ELSE #{PRIORITIES.size} END"))
  }

  before_save :sync_closed_at
  before_save :remember_actor, if: :will_save_change_to_status?
  after_create_commit :notify_created
  after_update_commit :notify_status_change, if: :saved_change_to_status?

  def self.initial_status = Trailticket.config.initial_status

  def self.final_statuses = Trailticket.config.final_statuses

  def self.final_status
    final_statuses.first
  end

  def final_status?
    self.class.final_statuses.include?(status)
  end
  alias status_closed? final_status?

  def closing?
    will_save_change_to_status? && final_status? &&
      self.class.final_statuses.exclude?(status_in_database)
  end

  (STATUSES - ['closed']).each do |name|
    define_method(:"status_#{name}?") { status == name }
  end

  def self.screenshots?
    method_defined?(:screenshot)
  end

  def needs_triage?
    Trailticket.config.triage && priority.nil?
  end

  def screenshot?
    self.class.screenshots? && screenshot.attached?
  end

  def close!(by:, message: nil)
    self.closing_message = message if message
    update!(status: self.class.final_status, closed_by: by)
  end

  def reopen!
    update!(status: self.class.initial_status)
  end

  private

  def sync_closed_at
    return unless will_save_change_to_status?

    if final_status?
      self.closed_at ||= Time.current
    else
      self.closed_at = nil
      self.closed_by = nil
    end
  end

  def prioritized_before_leaving_triage
    return unless Trailticket.config.triage && priority.nil? && will_save_change_to_status?
    return unless status_in_database == self.class.initial_status && !final_status?

    errors.add(:priority, :required_for_triage,
               message: "must be set before leaving #{self.class.initial_status}")
  end

  def remember_actor
    @status_actor = Trailticket::Current.actor
  end

  def notify_created
    Trailticket.config.on_ticket_created&.call(self)
  end

  def notify_status_change
    from, to = saved_change_to_status
    Trailticket.run_hook(Trailticket.config.on_status_changed, self, from, to, @status_actor)
  end
end
