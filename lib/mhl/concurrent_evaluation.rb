require 'concurrent'

module MHL
  # Evaluates the members of a population concurrently, with the
  # promise-based construct recommended by the authors of ruby's (fantastic)
  # concurrent gem, for objective functions that are thread safe.
  #
  # Concurrent::Promise (and Concurrent::Future) catch the exceptions raised
  # in their blocks: without checking for them, an exception raised by the
  # objective function would be silently ignored and the solver would go on
  # with unevaluated members, failing later with a misleading error. This
  # module waits for all the evaluations to finish and then raises in the
  # caller the first exception raised by the block (the original exception,
  # with its class, message and backtrace).
  module ConcurrentEvaluation
    # Calls the block with each item in a separate thread and returns the
    # array of the values it returned, in the original order.
    def self.map(items, &block)
      promises = items.map do |item|
        Concurrent::Promise.execute { block.call(item) }
      end

      # wait for all the spawned threads to finish, so that no evaluation is
      # still running when we return (or raise)
      promises.each(&:wait)

      failed = promises.find(&:rejected?)
      raise failed.reason if failed

      promises.map(&:value)
    end
  end
end
