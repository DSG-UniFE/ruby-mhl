require 'open3'
require 'rbconfig'
require 'timeout'

# Runs the Ruby examples of the README, each in its own process, so that they
# keep working as the library changes. Complete examples start with
# require 'mhl'; fragments that create a solver are run with it.
describe 'the README examples' do
  root = File.expand_path('../..', __dir__)
  readme = File.read(File.join(root, 'README.md'))

  # definitions that the README leaves to the reader
  preludes = {
    'workloads.each' => <<~RUBY,
      workloads = [Array.new(10, 1), Array.new(10, 2), Array.new(10, 0)]
      def cost(x, workload) = x.zip(workload).sum { |a, b| (a - b).abs }
    RUBY
  }

  examples = readme.to_enum(:scan, /```ruby\n(.*?)```/m).map do
    match = Regexp.last_match
    [readme[0...match.begin(0)].count("\n") + 1, match[1]]
  end

  examples.each do |line, code|
    complete = code.lstrip.start_with?("require 'mhl'")
    next unless complete || code.lstrip.start_with?('solver = MHL::')

    it "should run the example at line #{line}" do
      prelude = preludes.select { |marker, _| code.include?(marker) }.values.join
      program = (complete ? '' : "require 'mhl'\n") + prelude + code
      lib = File.join(root, 'lib')

      Open3.popen2e(RbConfig.ruby, '-I', lib, '-e', program) do |stdin, output, thread|
        stdin.close
        reader = Thread.new { output.read }
        unless thread.join(60)
          Process.kill(:KILL, thread.pid)
          raise Timeout::Error, "the example at line #{line} did not finish in 60 seconds"
        end
        status = thread.value
        text = reader.value
        raise "the example at line #{line} failed:\n#{text}" unless status.success?

        expect(status.success?).to be == true
      ensure
        reader&.join
      end
    end
  end
end
