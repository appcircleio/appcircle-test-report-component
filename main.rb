# frozen_string_literal: true

require 'json'
begin
  require_relative 'test_parser'
  require_relative 'coverage_parser'
rescue LoadError
  # nokogiri not available (e.g. bare test environment); TestParser and
  # CoverageParser will be unavailable at runtime.
end
require_relative 'xcode_parser'

SUITE_TOTAL_KEYS = %i[count failures errors skipped time].freeze

def blank?(value)
  value.nil? || value.empty?
end

def env_has_key(key)
  value = ENV[key]
  blank?(value) ? abort("Missing #{key}.") : value
end

def build_xcode_report(test_path, repo_path, output_path)
  if blank?(test_path)
    puts 'No test path given'
    return {}
  end

  begin
    parser = XcodeParser.new(test_path, repo_path, output_path)
    parser.parse
  rescue StandardError
    # It means User gave JUnit XML
    test_parser = TestParser.new(test_path)
    test_suites = test_parser.parse
    { coverage: {}, test_suites: test_suites }
  end
end

def build_generic_report(test_path, coverage_path, coverage_type)
  test_suites = {}
  coverage = {}
  if blank?(test_path)
    puts 'No test path given'
  else
    test_parser = TestParser.new(test_path)
    test_suites = test_parser.parse
  end
  if blank?(coverage_path)
    puts 'No coverage path given'
  else
    coverage_parser = CoverageParser.new(coverage_path, coverage_type)
    coverage = coverage_parser.parse
  end
  { coverage: coverage, test_suites: test_suites }
end

def build_report(platform, test_path, coverage_path, coverage_type, repo_path, output_path)
  if platform == 'ObjectiveCSwift'
    build_xcode_report(test_path, repo_path, output_path)
  else
    build_generic_report(test_path, coverage_path, coverage_type)
  end
end

def suite_value(suite, key)
  value = suite[key]
  raise "Test suite #{suite[:name].inspect} is missing '#{key}'" if value.nil?

  value
end

def summarize_test_suites(test_suites)
  totals = SUITE_TOTAL_KEYS.to_h { |key| [key, 0] }
  return totals unless test_suites&.count&.positive?

  SUITE_TOTAL_KEYS.each do |key|
    totals[key] = test_suites.reduce(0) { |t, suite| t + suite_value(suite, key) }
  end
  totals
end

def build_final_report(report)
  totals = summarize_test_suites(report[:test_suites])
  { coverage: report[:coverage],
    test_suites: totals.merge(suites: report[:test_suites]) }
end

def write_report(final_report, output_path)
  report_path = "#{output_path}/test_results.json"
  File.open(report_path, 'w') do |f|
    f.write(JSON.pretty_generate(final_report))
  end
  report_path
end

def export_report_path(env_file_path, report_path)
  File.open(env_file_path, 'a') do |f|
    f.puts "AC_TEST_REPORT_JSON_PATH=#{report_path}"
  end
end

if __FILE__ == $PROGRAM_NAME
  output_path = env_has_key('AC_OUTPUT_DIR')
  env_file_path = env_has_key('AC_ENV_FILE_PATH')
  repo_path = ENV['AC_REPOSITORY_DIR']
  platform = ENV['AC_PLATFORM_TYPE']
  test_path = ENV['AC_TEST_RESULT_PATH']
  coverage_path = ENV['AC_COVERAGE_RESULT_PATH']
  coverage_type = ENV['AC_JACOCO_COVERAGE_TYPE']

  puts "Platform #{platform}"
  report = build_report(platform, test_path, coverage_path, coverage_type, repo_path, output_path)
  final_report = build_final_report(report)
  report_path = write_report(final_report, output_path)
  export_report_path(env_file_path, report_path)
end
