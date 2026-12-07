# frozen_string_literal: true

# ─── Coverage (must start before loading main.rb) ─────────────────────────────
unless defined?(Coverage) && Coverage.running?
  require 'coverage'
  Coverage.start
end

# ─── Dependencies ─────────────────────────────────────────────────────────────
require 'rspec'
require 'rspec/core/formatters/base_formatter'
require 'open3'
require 'fileutils'
require 'tmpdir'
require 'json'

MAIN_RB      = File.expand_path('../main.rb', __dir__)

require MAIN_RB

# ─── Custom Formatter ─────────────────────────────────────────────────────────
class ReadableFormatter < RSpec::Core::Formatters::BaseFormatter
  RSpec::Core::Formatters.register(
    self,
    :example_group_started,
    :example_group_finished,
    :example_passed,
    :example_failed,
    :example_pending,
    :dump_summary
  )

  PASS  = "\e[32;1m[ PASS ]\e[0m"
  FAIL  = "\e[31;1m[ FAIL ]\e[0m"
  ERROR = "\e[31;1m[ERROR ]\e[0m"
  SKIP  = "\e[33;1m[ SKIP ]\e[0m"

  DIVIDER     = "\e[90m#{'─' * 72}\e[0m"
  DIVIDER_FAT = "\e[90m#{'═' * 72}\e[0m"

  def initialize(output)
    super
    @depth    = 0
    @failures = []
    @counts   = { passed: 0, failed: 0, pending: 0 }
  end

  # Top-level describe groups cycle through distinct colors
  GROUP_COLORS = [
    "\e[34;1m",  # bold blue
    "\e[35;1m",  # bold magenta
    "\e[36;1m",  # bold cyan
    "\e[33;1m",  # bold yellow
  ].freeze

  def example_group_started(notification)
    group = notification.group
    if group.parent_groups.size <= 1
      output.puts if @depth.zero?
      color = GROUP_COLORS[@depth % GROUP_COLORS.size]
      output.puts "  #{color}#{group.description}\e[0m"
    else
      output.puts "    #{'  ' * (@depth - 1)}\e[90m▸ \e[0m\e[37m#{group.description}\e[0m"
    end
    @depth += 1
  end

  def example_group_finished(_notification)
    @depth -= 1 if @depth > 0
  end

  def example_passed(notification)
    @counts[:passed] += 1
    print_example(PASS, notification.example)
  end

  def example_failed(notification)
    @counts[:failed] += 1
    ex    = notification.example
    exc   = ex.execution_result.exception
    badge = exc.is_a?(RSpec::Expectations::ExpectationNotMetError) ? FAIL : ERROR
    print_example(badge, ex)
    @failures << notification
  end

  def example_pending(notification)
    @counts[:pending] += 1
    ex = notification.example
    output.puts "    #{'  ' * [0, @depth - 1].max}#{SKIP}  #{ex.description}"
  end

  def dump_summary(notification)
    output.puts
    output.puts DIVIDER_FAT

    unless @failures.empty?
      output.puts "\n  \e[1;31mFailures:\e[0m\n"
      @failures.each_with_index do |n, i|
        ex  = n.example
        exc = ex.execution_result.exception
        output.puts "  \e[1m#{i + 1}) #{ex.full_description}\e[0m"
        exc.message.lines.first(6).each do |line|
          output.puts "     \e[31m#{line.rstrip}\e[0m"
        end
        output.puts "     \e[90m# #{ex.location}\e[0m"
        output.puts
      end
      output.puts DIVIDER
    end

    t   = notification.examples.size
    p   = @counts[:passed]
    f   = @counts[:failed]
    s   = @counts[:pending]
    sec = format('%.3fs', notification.duration)

    parts = ["\e[32m#{p} passed\e[0m"]
    parts << "\e[31m#{f} failed\e[0m"  if f > 0
    parts << "\e[33m#{s} pending\e[0m" if s > 0

    overall = f.zero? ? "\e[32;1m✔  All #{t} tests passed\e[0m" : "\e[31;1m✖  #{f} of #{t} tests failed\e[0m"
    output.puts "\n  #{overall}"
    output.puts "  #{parts.join('  |  ')}  \e[90m(#{sec})\e[0m"
    output.puts DIVIDER_FAT
  end

  private

  def print_example(badge, example)
    indent = '  ' * [0, @depth - 1].max
    time   = format('%.3fs', example.execution_result.run_time)
    output.puts "    #{indent}#{badge}  #{example.description}  \e[90m(#{time})\e[0m"
  end
end

# ─── Helpers ──────────────────────────────────────────────────────────────────

ENV_KEYS = %w[
  AC_REPOSITORY_DIR
  AC_PLATFORM_TYPE
  AC_OUTPUT_DIR
  AC_TEST_RESULT_PATH
  AC_COVERAGE_RESULT_PATH
  AC_JACOCO_COVERAGE_TYPE
  AC_ENV_FILE_PATH
].freeze

# Empty stand-in for the nokogiri gem so main.rb can be spawned in a bare
# environment. The ENV tests never reach the parsers, so they never call it.
NOKOGIRI_STUB_DIR = Dir.mktmpdir('nokogiri_stub')
File.write(File.join(NOKOGIRI_STUB_DIR, 'nokogiri.rb'), "module Nokogiri; end\n")
at_exit { FileUtils.rm_rf(NOKOGIRI_STUB_DIR) }

# Run main.rb in a subprocess with given ENV hash.
# Every AC_* key starts as nil so Open3.capture3 unsets it in the child,
# isolating the tests from the ambient environment.
def run_main(env = {})
  clean_env = ENV_KEYS.to_h { |k| [k, nil] }
                      .merge('RUBYOPT' => "-I#{NOKOGIRI_STUB_DIR}")
                      .merge(env)
  Open3.capture3(clean_env, "ruby #{MAIN_RB}")
end

def suite(name: 'Suite', count: 1, failures: 0, errors: 0, skipped: 0, time: 0.5)
  { name: name, count: count, failures: failures, errors: errors, skipped: skipped, time: time }
end

# ─── Tests ────────────────────────────────────────────────────────────────────

RSpec.describe '#blank?' do
  it 'returns false for a non-empty string' do
    expect(blank?('value')).to be(false)
  end

  it 'returns true for nil' do
    expect(blank?(nil)).to be(true)
  end

  it 'returns true for an empty string' do
    expect(blank?('')).to be(true)
  end

  it 'returns true for an empty hash' do
    expect(blank?({})).to be(true)
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#env_has_key' do
  around do |example|
    old = ENV['_TEST_VAR']
    example.run
    ENV['_TEST_VAR'] = old
  end

  before { allow($stderr).to receive(:write) }

  it 'returns the value when the key is set' do
    ENV['_TEST_VAR'] = 'hello'
    expect(env_has_key('_TEST_VAR')).to eq('hello')
  end

  it 'aborts with the key name when the key is missing' do
    ENV.delete('_TEST_VAR')
    expect { env_has_key('_TEST_VAR') }.to raise_error(SystemExit) { |e|
      expect(e.status).to eq(1)
      expect(e.message).to eq('Missing _TEST_VAR.')
    }
  end

  it 'aborts when the value is an empty string' do
    ENV['_TEST_VAR'] = ''
    expect { env_has_key('_TEST_VAR') }.to raise_error(SystemExit, 'Missing _TEST_VAR.')
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#build_xcode_report' do
  let(:xcode_parser) { instance_double(XcodeParser) }
  let(:test_parser_class) { Class.new { def initialize(_path); end } }

  before { stub_const('TestParser', test_parser_class) }

  context 'when the test path is nil' do
    it 'prints a notice and returns an empty report without parsing' do
      expect(XcodeParser).not_to receive(:new)
      expect { expect(build_xcode_report(nil, '/repo', '/out')).to eq({}) }
        .to output("No test path given\n").to_stdout
    end
  end

  context 'when the test path is empty' do
    it 'prints a notice and returns an empty report' do
      expect { expect(build_xcode_report('', '/repo', '/out')).to eq({}) }
        .to output(/No test path given/).to_stdout
    end
  end

  context 'when XcodeParser succeeds' do
    it 'returns the xcresult report and passes all paths to the parser' do
      xc_report = { coverage: { 'lineCoverage' => 0.5 }, test_suites: [suite] }
      expect(XcodeParser).to receive(:new).with('/t.xcresult', '/repo', '/out').and_return(xcode_parser)
      allow(xcode_parser).to receive(:parse).and_return(xc_report)
      expect(build_xcode_report('/t.xcresult', '/repo', '/out')).to eq(xc_report)
    end
  end

  context 'when XcodeParser fails (JUnit XML given)' do
    it 'falls back to TestParser with empty coverage' do
      allow(XcodeParser).to receive(:new).and_return(xcode_parser)
      allow(xcode_parser).to receive(:parse).and_raise(ArgumentError, 'Info.plist missing')
      junit = instance_double(test_parser_class)
      expect(TestParser).to receive(:new).with('/junit').and_return(junit)
      allow(junit).to receive(:parse).and_return([suite])
      expect(build_xcode_report('/junit', '/repo', '/out')).to eq(coverage: {}, test_suites: [suite])
    end
  end

  context 'when both XcodeParser and the JUnit fallback fail' do
    it 'propagates the fallback error' do
      allow(XcodeParser).to receive(:new).and_raise(RuntimeError, 'xcrun failed')
      allow(TestParser).to receive(:new).and_raise(RuntimeError, 'junit failed')
      expect { build_xcode_report('/bad', '/repo', '/out') }.to raise_error(RuntimeError, 'junit failed')
    end
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#build_generic_report' do
  let(:test_parser_class) { Class.new { def initialize(_path); end } }
  let(:coverage_parser_class) { Class.new { def initialize(_path, _type); end } }

  before do
    stub_const('TestParser', test_parser_class)
    stub_const('CoverageParser', coverage_parser_class)
  end

  context 'when neither test nor coverage path is given' do
    it 'prints both notices and returns empty test suites and coverage' do
      expect(TestParser).not_to receive(:new)
      expect(CoverageParser).not_to receive(:new)
      result = nil
      expect { result = build_generic_report(nil, '', 'LINE') }
        .to output("No test path given\nNo coverage path given\n").to_stdout
      expect(result).to eq(coverage: {}, test_suites: {})
    end
  end

  context 'when both paths are given' do
    it 'parses tests and coverage with the given coverage type' do
      tp = instance_double(test_parser_class)
      cp = instance_double(coverage_parser_class)
      coverage = { targets: [], coveredLines: 1, executableLines: 2, lineCoverage: 0.5 }
      expect(TestParser).to receive(:new).with('/tests').and_return(tp)
      expect(CoverageParser).to receive(:new).with('/cov', 'BRANCH').and_return(cp)
      allow(tp).to receive(:parse).and_return([suite])
      allow(cp).to receive(:parse).and_return(coverage)
      expect(build_generic_report('/tests', '/cov', 'BRANCH')).to eq(coverage: coverage, test_suites: [suite])
    end
  end

  context 'when only the test path is given' do
    it 'returns parsed suites and empty coverage' do
      tp = instance_double(test_parser_class, parse: [suite])
      allow(TestParser).to receive(:new).and_return(tp)
      result = nil
      expect { result = build_generic_report('/tests', nil, nil) }.to output(/No coverage path given/).to_stdout
      expect(result).to eq(coverage: {}, test_suites: [suite])
    end
  end

  context 'when only the coverage path is given' do
    it 'returns parsed coverage and empty test suites' do
      cp = instance_double(coverage_parser_class, parse: { lineCoverage: 1.0 })
      allow(CoverageParser).to receive(:new).and_return(cp)
      result = nil
      expect { result = build_generic_report('', '/cov', 'LINE') }.to output(/No test path given/).to_stdout
      expect(result).to eq(coverage: { lineCoverage: 1.0 }, test_suites: {})
    end
  end

  context 'when a parser raises' do
    it 'propagates the error' do
      allow(TestParser).to receive(:new).and_raise(RuntimeError, 'boom')
      expect { build_generic_report('/tests', nil, nil) }.to raise_error(RuntimeError, 'boom')
    end
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#build_report' do
  it "dispatches to build_xcode_report for 'ObjectiveCSwift'" do
    expect(self).to receive(:build_xcode_report).with('/t', '/repo', '/out').and_return(:xcode)
    expect(self).not_to receive(:build_generic_report)
    expect(build_report('ObjectiveCSwift', '/t', '/c', 'LINE', '/repo', '/out')).to eq(:xcode)
  end

  %w[Android Flutter ReactNative].each do |platform|
    it "dispatches to build_generic_report for '#{platform}'" do
      expect(self).to receive(:build_generic_report).with('/t', '/c', 'LINE').and_return(:generic)
      expect(build_report(platform, '/t', '/c', 'LINE', '/repo', '/out')).to eq(:generic)
    end
  end

  it 'dispatches to build_generic_report when the platform is nil' do
    expect(self).to receive(:build_generic_report).with(nil, nil, nil).and_return(:generic)
    expect(build_report(nil, nil, nil, nil, nil, nil)).to eq(:generic)
  end

  it 'propagates errors from the selected builder' do
    allow(self).to receive(:build_generic_report).and_raise(RuntimeError, 'parse failed')
    expect { build_report('Android', '/t', nil, nil, nil, nil) }.to raise_error(RuntimeError, 'parse failed')
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#suite_value' do
  it 'returns the value for a present key' do
    expect(suite_value(suite(count: 3), :count)).to eq(3)
  end

  it 'returns zero values as-is' do
    expect(suite_value(suite(failures: 0), :failures)).to eq(0)
  end

  it 'raises with the suite name and key when the key is missing' do
    expect { suite_value({ name: 'LoginTests' }, :count) }
      .to raise_error(RuntimeError, /"LoginTests" is missing 'count'/)
  end

  it 'raises when the value is nil' do
    expect { suite_value(suite.merge(time: nil), :time) }.to raise_error(RuntimeError, /missing 'time'/)
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#summarize_test_suites' do
  let(:zeros) { { count: 0, failures: 0, errors: 0, skipped: 0, time: 0 } }

  it 'sums every counter across suites' do
    suites = [
      suite(count: 3, failures: 1, errors: 0, skipped: 1, time: 1.5),
      suite(count: 2, failures: 0, errors: 1, skipped: 0, time: 0.25)
    ]
    expect(summarize_test_suites(suites))
      .to eq(count: 5, failures: 1, errors: 1, skipped: 1, time: 1.75)
  end

  it 'returns zeros for nil' do
    expect(summarize_test_suites(nil)).to eq(zeros)
  end

  it 'returns zeros for an empty array' do
    expect(summarize_test_suites([])).to eq(zeros)
  end

  it 'returns zeros for an empty hash (no test path given)' do
    expect(summarize_test_suites({})).to eq(zeros)
  end

  it 'raises with context when a suite is missing a counter' do
    expect { summarize_test_suites([suite, { name: 'Broken', count: 1 }]) }
      .to raise_error(RuntimeError, /"Broken" is missing 'failures'/)
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#build_final_report' do
  it 'merges totals with the suites and keeps coverage' do
    suites = [suite(count: 2, failures: 1, time: 1.0)]
    report = build_final_report(coverage: { lineCoverage: 0.8 }, test_suites: suites)
    expect(report).to eq(
      coverage: { lineCoverage: 0.8 },
      test_suites: { count: 2, failures: 1, errors: 0, skipped: 0, time: 1.0, suites: suites }
    )
  end

  it 'keeps the JSON key order of the original report' do
    report = build_final_report(coverage: {}, test_suites: [suite])
    expect(report.keys).to eq(%i[coverage test_suites])
    expect(report[:test_suites].keys).to eq(%i[count failures errors skipped time suites])
  end

  it 'produces zero totals and nil fields for an empty report' do
    expect(build_final_report({})).to eq(
      coverage: nil,
      test_suites: { count: 0, failures: 0, errors: 0, skipped: 0, time: 0, suites: nil }
    )
  end

  it 'propagates errors for malformed suites' do
    expect { build_final_report(test_suites: [{ name: 'X' }]) }.to raise_error(RuntimeError, /missing 'count'/)
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#write_report' do
  let(:tmpdir) { Dir.mktmpdir('write_report_test') }
  after { FileUtils.rm_rf(tmpdir) }

  it 'writes pretty JSON to test_results.json and returns its path' do
    final = { coverage: {}, test_suites: { count: 0 } }
    path = write_report(final, tmpdir)
    expect(path).to eq("#{tmpdir}/test_results.json")
    expect(File.read(path)).to eq(JSON.pretty_generate(final))
  end

  it 'overwrites an existing report' do
    File.write(File.join(tmpdir, 'test_results.json'), 'old')
    write_report({ coverage: nil }, tmpdir)
    expect(JSON.parse(File.read(File.join(tmpdir, 'test_results.json')))).to eq('coverage' => nil)
  end

  it 'raises when the output directory does not exist' do
    expect { write_report({}, File.join(tmpdir, 'missing')) }.to raise_error(Errno::ENOENT)
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe '#export_report_path' do
  let(:tmpdir) { Dir.mktmpdir('export_test') }
  let(:env_file) { File.join(tmpdir, 'env') }
  after { FileUtils.rm_rf(tmpdir) }

  it 'appends AC_TEST_REPORT_JSON_PATH to the env file' do
    File.write(env_file, "EXISTING=1\n")
    export_report_path(env_file, '/out/test_results.json')
    expect(File.read(env_file)).to eq("EXISTING=1\nAC_TEST_REPORT_JSON_PATH=/out/test_results.json\n")
  end

  it 'creates the env file when it does not exist' do
    export_report_path(env_file, '/out/test_results.json')
    expect(File.read(env_file)).to eq("AC_TEST_REPORT_JSON_PATH=/out/test_results.json\n")
  end

  it 'raises when the env file directory does not exist' do
    expect { export_report_path(File.join(tmpdir, 'no', 'env'), '/x') }.to raise_error(Errno::ENOENT)
  end
end

# ─────────────────────────────────────────────────────────────────────────────

RSpec.describe 'ENV validation' do
  let(:tmpdir)   { Dir.mktmpdir('env_val_test') }
  let(:out_dir)  { Dir.mktmpdir('out', tmpdir) }
  let(:env_file) { File.join(tmpdir, 'ac_env') }
  let(:base_env) { { 'AC_OUTPUT_DIR' => out_dir, 'AC_ENV_FILE_PATH' => env_file } }
  after { FileUtils.rm_rf(tmpdir) }

  # AC_OUTPUT_DIR and AC_ENV_FILE_PATH are mandatory: the step cannot write its
  # output without them.
  %w[AC_OUTPUT_DIR AC_ENV_FILE_PATH].each do |key|
    { 'missing' => nil, 'empty' => '' }.each do |state, value|
      context "#{key} is #{state}" do
        it "exits non-zero with 'Missing #{key}.'" do
          _out, err, status = run_main(base_env.merge(key => value))
          expect(status.exitstatus).not_to eq(0)
          expect(err).to include("Missing #{key}.")
          expect(File.exist?(File.join(out_dir, 'test_results.json'))).to be(false)
        end
      end
    end
  end

  # The remaining variables are optional by design (the component tolerates
  # their absence), so missing/empty must keep exiting 0 without an error.
  {
    'AC_REPOSITORY_DIR'       => { 'AC_PLATFORM_TYPE' => 'ObjectiveCSwift' },
    'AC_PLATFORM_TYPE'        => {},
    'AC_TEST_RESULT_PATH'     => {},
    'AC_COVERAGE_RESULT_PATH' => {},
    'AC_JACOCO_COVERAGE_TYPE' => {}
  }.each do |key, extra_env|
    { 'missing' => nil, 'empty' => '' }.each do |state, value|
      context "#{key} is #{state}" do
        it 'still succeeds and exports the report path' do
          out, err, status = run_main(base_env.merge(extra_env).merge(key => value))
          expect(status.exitstatus).to eq(0), "stderr: #{err}"
          expect(err).not_to include('Missing')
          expect(out).to include('No test path given')
          expect(File.read(env_file)).to eq("AC_TEST_REPORT_JSON_PATH=#{out_dir}/test_results.json\n")
        end
      end
    end
  end

  context 'AC_PLATFORM_TYPE is not ObjectiveCSwift and no paths are given' do
    it 'reports missing test and coverage paths and writes an empty report' do
      out, _err, status = run_main(base_env.merge('AC_PLATFORM_TYPE' => 'Android'))
      expect(status.exitstatus).to eq(0)
      expect(out).to include('Platform Android', 'No test path given', 'No coverage path given')
      report = JSON.parse(File.read(File.join(out_dir, 'test_results.json')))
      expect(report).to eq(
        'coverage' => {},
        'test_suites' => { 'count' => 0, 'failures' => 0, 'errors' => 0, 'skipped' => 0, 'time' => 0, 'suites' => {} }
      )
    end
  end

  context 'when the nokogiri gem cannot be loaded' do
    it 'fails fast with LoadError before doing any work' do
      _out, err, status = run_main(base_env.merge('RUBYOPT' => nil, 'GEM_PATH' => tmpdir, 'GEM_HOME' => tmpdir))
      expect(status.exitstatus).not_to eq(0)
      expect(err).to match(/cannot load such file -- nokogiri \(LoadError\)/)
      expect(File.exist?(File.join(out_dir, 'test_results.json'))).to be(false)
    end
  end

  context 'AC_PLATFORM_TYPE is ObjectiveCSwift and no test path is given' do
    it 'writes a report with nil coverage and suites' do
      out, _err, status = run_main(base_env.merge('AC_PLATFORM_TYPE' => 'ObjectiveCSwift'))
      expect(status.exitstatus).to eq(0)
      expect(out).not_to include('No coverage path given')
      report = JSON.parse(File.read(File.join(out_dir, 'test_results.json')))
      expect(report['coverage']).to be_nil
      expect(report['test_suites']['suites']).to be_nil
    end
  end
end

# ─── Coverage Report ──────────────────────────────────────────────────────────
def print_coverage_report
  return unless defined?(Coverage) && Coverage.running?

  result = begin
    Coverage.result(stop: false, clear: false)
  rescue ArgumentError
    Coverage.result
  end

  main_path = result.keys.find { |p| p&.end_with?('main.rb') }
  return puts("\nCoverage: main.rb not found in results") unless main_path

  data      = result[main_path]
  lines     = data.each_with_index.reject { |c, _| c.nil? }
  total     = lines.size
  covered   = lines.count { |c, _| c.to_i > 0 }
  pct       = total.positive? ? (covered * 100.0 / total).round(1) : 100.0
  uncovered = lines.select { |c, _| c.to_i == 0 }.map { |_, i| i + 1 }

  color = pct == 100 ? "\e[32;1m" : pct >= 80 ? "\e[33m" : "\e[31m"
  bar_filled = (pct / 5).round
  bar = "\e[32m" + '█' * bar_filled + "\e[90m" + '░' * (20 - bar_filled) + "\e[0m"

  puts "\n\e[90m#{'═' * 72}\e[0m"
  puts '  Coverage Report'
  puts "\e[90m#{'─' * 72}\e[0m"
  puts "  main.rb  #{bar}  #{color}#{pct}%\e[0m  (#{covered}/#{total} lines)"
  if uncovered.any? && uncovered.size <= 20
    puts "  Uncovered lines: \e[90m#{uncovered.join(', ')}\e[0m"
  elsif uncovered.any?
    puts "  Uncovered lines: \e[90m#{uncovered.first(15).join(', ')} … (+#{uncovered.size - 15} more)\e[0m"
  end
  puts "\e[90m#{'═' * 72}\e[0m"
end

# ─── Runner ───────────────────────────────────────────────────────────────────
if __FILE__ == $PROGRAM_NAME
  RSpec.configure do |config|
    config.add_formatter ReadableFormatter
    config.color        = true
    config.order        = :defined
  end

  exit_code = RSpec::Core::Runner.run(['--order', 'defined'])
  print_coverage_report
  exit exit_code
end
