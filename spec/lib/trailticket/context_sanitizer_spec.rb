# frozen_string_literal: true

RSpec.describe Trailticket::ContextSanitizer do
  def sanitize(raw)
    described_class.call(raw)
  end

  it 'keeps known keys only' do
    out = sanitize(page: { url: 'https://a.test', title: 'Home', evil: 'x', nested: { a: 1 } },
                   extra: 'nope')
    expect(out).to eq('page' => { 'url' => 'https://a.test', 'title' => 'Home' })
  end

  it 'masks sensitive fields even if the browser did not' do
    out = sanitize(fields: [
                     { name: 'user[name]', value: 'Ana' },
                     { name: 'user[password]', value: 'hunter2' },
                     { name: 'doc', label: 'CPF', value: '123' },
                     { name: 'contact', value: 'x', masked: true },
                     { name: 'user[email]', value: 'a@b.c' },
                     { name: 'pw', type: 'password', value: 's' }
                   ])
    values = out['fields'].to_h { |field| [field['name'], field['value']] }

    expect(values).to eq(
      'user[name]' => 'Ana',
      'user[password]' => '[FILTERED]',
      'doc' => '[FILTERED]',
      'contact' => '[FILTERED]',
      'user[email]' => '[FILTERED]',
      'pw' => '[FILTERED]'
    )
  end

  context 'when capture_field_values is disabled' do
    before { Trailticket.config.capture_field_values = false }
    after { Trailticket.config.capture_field_values = true }

    it 'drops field values entirely' do
      out = sanitize(fields: [{ name: 'q', value: 'hello' }])
      expect(out['fields'].first).to eq('name' => 'q', 'filled' => true, 'masked' => false)
    end
  end

  it 'filters sensitive query params in urls' do
    out = sanitize(trail: [{ type: 'visit',
                             url: 'https://a.test/r?reset_password_token=abc&page=2' }])
    expect(out['trail'].first['url'])
      .to eq('https://a.test/r?reset_password_token=%5BFILTERED%5D&page=2')
  end

  describe '.clean_url' do
    it 'masks sensitive query params' do
      expect(described_class.clean_url('https://a.test/r?token=abc&page=2'))
        .to eq('https://a.test/r?token=%5BFILTERED%5D&page=2')
    end

    it 'leaves urls without query untouched' do
      expect(described_class.clean_url('https://a.test/r')).to eq('https://a.test/r')
    end
  end

  it 'caps lists and truncates strings' do
    out = sanitize(trail: Array.new(80) { |i| { type: 'click', label: 'x' * 1000, at: i.to_s } })

    expect(out['trail'].size).to eq(50)
    expect(out['trail'].last['at']).to eq('79')
    expect(out['trail'].first['label'].length).to be <= 501
  end

  it 'accepts a JSON string and ignores garbage' do
    expect(sanitize('{"page":{"title":"Home"}}').dig('page', 'title')).to eq('Home')
    expect(sanitize('not json')).to eq({})
    expect(sanitize(nil)).to eq({})
  end

  it 'masks sensitive params in the fragment and keeps anchors' do
    urls = %w[https://a.test/cb#access_token=abc&tab=1 https://a.test/#/reset?token=abc
              https://a.test/doc#intro].map { |url| described_class.clean_url(url) }

    expect(urls).to eq(%w[https://a.test/cb#access_token=[FILTERED]&tab=1
                          https://a.test/#/reset?token=[FILTERED] https://a.test/doc#intro])
  end

  it 'removes the credentials of a URL' do
    expect(described_class.clean_url('https://bob:p@ss@a.test/x')).to eq('https://a.test/x')
    expect(described_class.clean_url('https://a.test/@bob')).to eq('https://a.test/@bob')
  end

  it 'drops the query and the fragment of an invalid URL' do
    expect(described_class.clean_url('https://a.test/á b#token=abc'))
      .to eq('https://a.test/á b#[FILTERED]')
  end

  it 'masks sensitive params in error messages and stacks' do
    out = sanitize(errors: [{ message: 'GET https://u:p@a.test/?token=abc&page=2 failed',
                              stack: 'at /x?api_key=abc:1:2' }])

    expect(out['errors']).to eq(
      [{ 'message' => 'GET https://a.test/?token=[FILTERED]&page=2 failed',
         'stack' => 'at /x?api_key=[FILTERED]' }]
    )
  end

  it 'masks credential names, but not names that only contain "code"' do
    names = %w[api_key apiKey authorization jwt code signature session_id zipcode]
    masked = names.select { |name| described_class.new({}, Trailticket.config).sensitive?(name) }

    expect(masked).to eq(names - ['zipcode'])
  end

  it 'is fast with hostile text' do
    text = ['a' * 200_000, 'http://' * 30_000, '=' * 200_000].join(' ')
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    described_class.clean_url(text)
    sanitize(errors: Array.new(20) { { message: text, stack: text } })

    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 2
  end
end
