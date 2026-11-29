require 'concurrent'
require 'logger'
require 'securerandom'

require 'mhl/dominance_utils'
require 'mhl/parallel_evaluation'
require 'mhl/genetic_operators_utils'

module MHL
  # This solver implements a multi-objective random search: at every
  # iteration it samples a batch of points uniformly in the search space
  # (or with a user-supplied random_position_func), evaluates them, and keeps
  # an archive of the non-dominated solutions found so far.
  #
  # It is meant as a baseline for the multi-objective solvers (NSGA2Solver,
  # MOEADSolver): with the same number of function evaluations, a solver
  # should find a Pareto front at least as good as the random search one.
  #
  # Budget: each iteration evaluates population_size points. NSGA2Solver
  # evaluates 2 * population_size points in the first generation and
  # population_size points in each following one, so G generations of NSGA-II
  # match G + 1 iterations of random search with the same population size.
  #
  # All objectives are minimized. If you need to maximize an objective,
  # negate it in the objective function.
  class RandomSearchSolver
    include GeneticOperatorsUtils

    attr_reader :best_positions

    DEFAULT_POPULATION_SIZE = 40

    def initialize(opts = {})
      @population_size = (opts[:population_size] || DEFAULT_POPULATION_SIZE).to_i
      unless @population_size and @population_size > 0
        raise ArgumentError, 'Population size must be a positive integer!'
      end

      @constraints = opts[:constraints]
      unless @constraints and @constraints[:min] and @constraints[:max]
        raise ArgumentError, 'Constraints with :min and :max arrays are required!'
      end

      @dimensions = @constraints[:min].size
      unless @constraints[:max].size == @dimensions
        raise ArgumentError, 'Constraints :min and :max must have the same dimension!'
      end

      @num_objectives = opts[:num_objectives].to_i
      raise ArgumentError, 'Number of objectives must be at least 2!' unless @num_objectives and @num_objectives >= 2

      @random_position_func = opts[:random_position_func]

      @exit_condition = opts[:exit_condition]

      # opts[:seed] (integer) or opts[:random] (a Random) makes the search
      # reproducible. Without them, SecureRandom is used.
      @random = GeneticOperatorsUtils.random_from_options(opts)

      @logger = case opts[:logger]
                when :stdout
                  Logger.new(STDOUT)
                when :stderr
                  Logger.new(STDERR)
                else
                  opts[:logger]
                end

      @quiet = opts[:quiet]

      @best_positions = []

      return unless @logger && opts[:log_level]

      @logger.level = opts[:log_level]
    end

    # This is the method that solves the multi-objective optimization problem
    #
    # Parameter func is supposed to be a method (or a Proc, a lambda, or any
    # callable object) that accepts a solution vector as argument and returns
    # an array of objective values. All objectives are minimized.
    #
    # The exit condition is called as exit_condition.call(iteration, archive),
    # like the generation and Pareto front of NSGA2Solver.
    #
    # Returns the non-dominated solutions found, each represented as
    # { variables: [...], objectives: [...] }.
    def solve(func, params = {})
      archive = []
      iteration = 0

      # default behavior is to loop forever
      begin
        iteration += 1
        @logger.info("Random search - Starting iteration #{iteration}") if @logger

        batch = sample_batch
        evaluate_population(batch, func, params[:concurrent], params[:processes])

        # keep only the non-dominated solutions of the archive and the batch
        combined = archive + batch
        fronts = DominanceUtils.fast_non_dominated_sort(combined)
        archive = fronts[0].map { |i| combined[i] }

        @best_positions << archive.size

        # print results
        @logger.info "> iteration #{iteration}, pareto front size: #{archive.size}" if @logger and !@quiet
      end while @exit_condition.nil? or !@exit_condition.call(iteration, archive)

      archive.map do |ind|
        { variables: ind[:variables].dup, objectives: ind[:objectives].dup }
      end
    end

    private

    def sample_batch
      Array.new(@population_size) do
        position = if @random_position_func
                     @random_position_func.call
                   else
                     @constraints[:min].zip(@constraints[:max]).map do |min_i, max_i|
                       min_i + random_uniform * (max_i - min_i)
                     end
                   end
        { variables: position }
      end
    end

    # processes: N (> 1) evaluates in N child processes (ParallelEvaluation);
    # concurrent: true uses threads (useful only for I/O-bound functions).
    def evaluate_population(population, func, concurrent, processes = nil)
      if processes && processes.to_i > 1
        ParallelEvaluation.call(population, func, processes.to_i)
      elsif concurrent
        # the function to optimize is thread safe: call it multiple times in
        # a concurrent fashion
        promises = population.map do |member|
          Concurrent::Promise.execute do
            member[:objectives] = func.call(member[:variables])
          end
        end

        # wait for all the spawned threads to finish
        promises.map(&:wait)
      else
        # the function to optimize is not thread safe: call it multiple times
        # in a sequential fashion
        population.each do |member|
          member[:objectives] = func.call(member[:variables])
        end
      end
    end
  end
end
