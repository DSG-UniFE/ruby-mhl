require 'mhl/concurrent_evaluation'
require 'mhl/parallel_evaluation'

module MHL
  # Evaluates the target function on a set of points, as requested by the
  # parameters of the solvers' solve methods:
  #
  # * processes: N (N > 1) evaluates in N child processes (see
  #   ParallelEvaluation), so CPU-bound target functions run in parallel
  #   despite the GVL; it has priority over concurrent;
  # * concurrent: true evaluates in multiple threads (see
  #   ConcurrentEvaluation), which is useful only for target functions that
  #   spend most of their time waiting (e.g., for an external simulator);
  # * otherwise, the target function is evaluated sequentially (as required
  #   for functions that are not thread safe).
  module Evaluation
    # Returns the array of the values of func on the given points, in the
    # original order.
    def self.map(points, func, concurrent: false, processes: nil)
      if processes && processes.to_i > 1
        ParallelEvaluation.map(points, processes.to_i) { |x| func.call(x) }
      elsif concurrent
        ConcurrentEvaluation.map(points) { |x| func.call(x) }
      else
        points.map { |x| func.call(x) }
      end
    end
  end
end
