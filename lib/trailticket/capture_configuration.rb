# frozen_string_literal: true

# What is collected with a ticket, what is masked and the limits.
module Trailticket::CaptureConfiguration
  SENSITIVE_FIELDS = (
    %w[pass secret token card cvv cvc cpf cnpj ssn iban authorization jwt signature] +
    [/api[-_]?key/i, /\A(otp|pin|code|session[-_]?id)\z/i]
  ).freeze

  # Extra field/param names to mask, on top of Rails' filter_parameters.
  # Strings match as substrings, like filter_parameters.
  attr_accessor :sensitive_fields

  # Store the values of filled-in fields (sensitive ones are always masked).
  # When false, only which fields were filled is kept.
  attr_accessor :capture_field_values

  # Limits applied on the server.
  # max_body_length is for the text of tickets and messages (longer ones are invalid).
  attr_accessor :max_trail_entries, :max_fields, :max_errors, :max_value_length, :max_body_length

  # Screenshot limits.
  attr_accessor :max_screenshot_bytes, :screenshot_content_types

  private

  def capture_defaults
    @sensitive_fields = SENSITIVE_FIELDS.dup
    @capture_field_values = true
    @max_trail_entries = 50
    @max_fields = 100
    @max_errors = 20
    @max_value_length = 500
    @max_body_length = 20_000
    screenshot_defaults
  end

  def screenshot_defaults
    @max_screenshot_bytes = 5 * 1024 * 1024
    @screenshot_content_types = %w[image/png image/jpeg image/webp]
  end
end
