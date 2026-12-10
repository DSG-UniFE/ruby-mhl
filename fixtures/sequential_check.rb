# frozen_string_literal: true

# Helper for the tests checking that solvers evaluate non-thread safe
# functions sequentially.
module SequentialCheck
  # Wraps func so that it raises an error if called while another call is in
  # progress. To widen the window in which concurrent calls would be
  # detected, one call every sleep_every sleeps for sleep_time seconds
  # (sleeping at every call would make the tests needlessly slow, as short
  # sleeps typically last longer than requested).
  def self.wrap(func, sleep_every: 10, sleep_time: 0.0005)
    mutex = Mutex.new
    calls = 0
    lambda do |*args|
      raise 'Sequential call check failed' if mutex.locked?

      mutex.synchronize do
        calls += 1
        sleep sleep_time if (calls % sleep_every).zero?
        func.call(*args)
      end
    end
  end
end
