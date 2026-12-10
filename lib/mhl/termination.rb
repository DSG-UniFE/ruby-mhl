module MHL
  # Exit condition shared by the solvers.
  module Termination
    # number of iterations after which a solver without exit condition stops
    DEFAULT_MAX_ITERATIONS = 1000

    private

    # Sets @exit_condition from the solver options:
    # * exit_condition: a callable object receiving the iteration number and
    #   the best result so far (the Pareto front, for the multi-objective
    #   solvers), which returns true to stop the search;
    # * max_iterations: the maximum number of iterations. Without an exit
    #   condition, the search stops after max_iterations (default
    #   DEFAULT_MAX_ITERATIONS); with one, it stops when either is met.
    def setup_exit_condition(opts)
      max_iterations = opts[:max_iterations]
      unless max_iterations.nil? || (max_iterations.is_a?(Integer) && max_iterations > 0)
        raise ArgumentError, 'max_iterations must be a positive integer!'
      end

      exit_condition = opts[:exit_condition]
      @exit_condition =
        if exit_condition && max_iterations
          ->(iter, best) { iter >= max_iterations || exit_condition.call(iter, best) }
        elsif exit_condition
          exit_condition
        else
          max_iterations ||= DEFAULT_MAX_ITERATIONS
          ->(iter, _best) { iter >= max_iterations }
        end
    end
  end
end
