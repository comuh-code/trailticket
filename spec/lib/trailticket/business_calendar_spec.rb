# frozen_string_literal: true

RSpec.describe Trailticket::BusinessCalendar do
  subject(:calendar) do
    described_class.new(**SlaHelpers::WORKWEEK, holidays: holidays, time_zone: SlaHelpers::ZONE)
  end

  let(:holidays) { ['2026-12-25'] }

  def at(text) = local(text)

  describe '#advance' do
    it 'adds business minutes inside the same day' do
      expect(calendar.advance(at('2026-12-07 10:00'), minutes: 180)).to eq(at('2026-12-07 13:00'))
      expect(calendar.advance(at('2026-12-07 10:00'), hours: 2)).to eq(at('2026-12-07 12:00'))
    end

    it 'carries what is left to the next opening' do
      expect(calendar.advance(at('2026-12-07 16:30'), minutes: 180)).to eq(at('2026-12-08 10:30'))
    end

    it 'skips the weekend' do
      expect(calendar.advance(at('2026-12-11 17:00'), minutes: 180)).to eq(at('2026-12-14 11:00'))
      expect(calendar.advance(at('2026-12-11 15:20'), days: 1)).to eq(at('2026-12-14 15:20'))
    end

    it 'skips holidays, given as a list or a callable' do
      expect(calendar.advance(at('2026-12-24 15:00'), days: 1)).to eq(at('2026-12-28 15:00'))
      expect(calendar.advance(at('2026-12-24 17:00'), minutes: 120)).to eq(at('2026-12-28 10:00'))

      christmas_day = ->(date) { date.month == 12 && date.day == 25 }
      options = { holidays: christmas_day, time_zone: SlaHelpers::ZONE }
      christmas = described_class.new(**SlaHelpers::WORKWEEK, **options)
      expect(christmas.advance(at('2026-12-24 15:00'), days: 2)).to eq(at('2026-12-29 15:00'))
    end

    it 'starts counting at the next opening when the time is outside business hours' do
      expect(calendar.advance(at('2026-12-07 07:00'), minutes: 30)).to eq(at('2026-12-07 09:30'))
      expect(calendar.advance(at('2026-12-07 20:00'), days: 1)).to eq(at('2026-12-09 09:00'))
      expect(calendar.advance(at('2026-12-12 11:00'), minutes: 30)).to eq(at('2026-12-14 09:30'))
      expect(calendar.advance(at('2026-12-25 11:00'), days: 2)).to eq(at('2026-12-30 09:00'))
    end

    it 'converts UTC times to the business time zone' do
      expect(calendar.advance(Time.utc(2026, 12, 7, 12), minutes: 60)).to eq(at('2026-12-07 10:00'))
    end

    it 'rejects a span that is not one unit with a positive integer' do
      expect { calendar.advance(at('2026-12-07 10:00'), minutes: 0) }.to raise_error(ArgumentError)
      expect { calendar.advance(at('2026-12-07 10:00'), weeks: 1) }.to raise_error(ArgumentError)
      expect { calendar.advance(at('2026-12-07 10:00'), days: 1, minutes: 5) }
        .to raise_error(ArgumentError, /must be one of/)
    end
  end

  describe '#business_seconds_between' do
    it 'counts only business time' do
      expect(calendar.business_seconds_between(at('2026-12-07 09:48'), at('2026-12-07 10:00')))
        .to eq(12 * 60)
      expect(calendar.business_seconds_between(at('2026-12-07 17:50'), at('2026-12-08 09:10')))
        .to eq(20 * 60)
      expect(calendar.business_seconds_between(at('2026-12-11 17:00'), at('2026-12-14 10:00')))
        .to eq(2 * 3600)
      expect(calendar.business_seconds_between(at('2026-12-24 17:30'), at('2026-12-28 09:30')))
        .to eq(60 * 60)
    end

    it 'is zero when the end comes before the opening or before the start' do
      expect(calendar.business_seconds_between(at('2026-12-07 07:00'), at('2026-12-07 08:30')))
        .to eq(0)
      expect(calendar.business_seconds_between(at('2026-12-12 10:00'), at('2026-12-13 10:00')))
        .to eq(0)
      expect(calendar.business_seconds_between(at('2026-12-07 12:00'), at('2026-12-07 10:00')))
        .to eq(0)
    end
  end

  describe '#span_seconds' do
    it 'counts a business day as the length of the shift' do
      expect(calendar.span_seconds(days: 2)).to eq(18 * 3600)
      expect(calendar.span_seconds(minutes: 30)).to eq(1800)
    end
  end

  describe 'invalid setup' do
    def build(**overrides)
      described_class.new(**SlaHelpers::WORKWEEK, **overrides)
    end

    it 'explains what is wrong' do
      expect { build(days: %i[funday]) }.to raise_error(ArgumentError, /days must be some of/)
      expect { build(days: []) }.to raise_error(ArgumentError, /days must be some of/)
      expect { build(opens: '9h') }.to raise_error(ArgumentError, /opens must be HH:MM/)
      expect { build(opens: '18:00', closes: '09:00') }
        .to raise_error(ArgumentError, /opens must be before closes/)
      expect { build(holidays: 2026) }.to raise_error(ArgumentError, /list of dates/)
      expect { build(holidays: ['25/12/2026']) }.to raise_error(ArgumentError, /YYYY-MM-DD/)
    end

    it 'accepts full day names' do
      expect(build(days: %w[Monday]).business_day?(Date.new(2026, 12, 7))).to be(true)
    end

    it 'stops instead of looping when there is no business day ahead' do
      never = build(holidays: ->(_date) { true })

      expect { never.advance(at('2026-12-07 10:00'), minutes: 1) }
        .to raise_error(Trailticket::Error, /no business day/)
    end
  end
end
