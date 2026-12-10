require 'erv'
require 'logger'
require 'mhl/logging'
require 'mhl/termination'
require 'concurrent'
require 'mhl/evaluation'
require 'mhl/genetic_operators_utils'

# Grey Wolf Optimizer (GWO) is a population-based optimization algorithm
# that is inspired by the social hierarchy and hunting behavior of grey wolves.
# Seyedali Mirjalili, Seyed Mohammad Mirjalili, Andrew Lewis, Grey Wolf Optimizer,
# Advances in Engineering Software, Volume 69, March 2014, Pages 46-61.
#
# Like the other single-objective solvers of ruby-mhl, it maximizes the target
# function: the alpha, beta and delta wolves are the three wolves with the
# highest fitness. (Before version 0.5.0 it minimized it.)


module MHL
  class GreyWolfSolver 
    include Logging
    include Termination

    DEFAULT_POPULATION_SIZE = 30
    DEFAULT_ITERATIONS = 100

    # evaluations: number of evaluations of the target function in the last run
    # fitness_history: the best fitness found after each iteration in the last run
    attr_reader :fitness_history, :evaluations

    # deprecated name of fitness_history
    def best_positions
      warn 'best_positions is deprecated: use fitness_history', category: :deprecated, uplevel: 1
      @fitness_history
    end

    def initialize(opts)
      # number of wolves (default 30, as in [MIRJALILI14])
      @population_size = (opts[:population_size] || DEFAULT_POPULATION_SIZE).to_i

      # the alpha, beta and delta wolves must be distinct
      unless @population_size >= 4
        raise ArgumentError, 'Population size must be at least 4!'
      end

      # iterations: the number of iterations over which the coefficient a
      # decreases from 2 to 0 (default: max_iterations, if given, or 100).
      # Without an exit condition, the search stops after these iterations.
      # As in the other solvers, max_iterations: also limits the number of
      # iterations when there is an exit condition.
      @max_iterations = (opts[:iterations] || opts[:max_iterations] || DEFAULT_ITERATIONS).to_i
      unless @max_iterations > 0
        raise ArgumentError, 'Number of iterations must be positive!'
      end
      setup_exit_condition(
        exit_condition: opts[:exit_condition],
        max_iterations: opts[:max_iterations] || (opts[:exit_condition] ? nil : @max_iterations)
      )
      @start_population = opts[:start_population]
      # constraints: { min: [...], max: [...] }, the bounds of the search space
      # (without them, wolves start in [0, 1] along each dimension and are not
      # bounded)
      @constraints = opts[:constraints]
      # seed: (an integer) or random: (a Random instance) makes the search
      # reproducible: every random choice of the solver comes from this
      # generator. Without them, a new generator is used (not Ruby's global one,
      # so that a target function calling srand does not affect the search).
      @random = GeneticOperatorsUtils.random_from_options(opts) || Random.new
      @dimensions = opts[:dimensions] || @constraints&.dig(:min)&.size ||
                    @start_population&.first&.size
      raise ArgumentError, 'Number of dimensions required!' unless @dimensions
      @evaluations = 0

      setup_logger(opts)

      @fitness_history = []

    end

    def initialize_population
      # Initialize the population according to the constraints
      Array.new(@population_size) do
        if @constraints
          @constraints[:min].zip(@constraints[:max]).map do |min_i, max_i|
            min_i + @random.rand * (max_i - min_i)
          end
        else
          # no constraints are given here, therefore we assume that wolves
          # are going to be initialized in the range [0, 1]
          Array.new(@dimensions) { @random.rand }
        end
      end
    end

    # misspelled name of initialize_population, kept for compatibility
    alias initialize_poupulation initialize_population

    # Implements the GWO algorithm and solve
    #
    # Like the other solvers, it evaluates the target function in N child
    # processes with processes: N, or in multiple threads with concurrent: true
    # (see Evaluation).
    def solve(func, params={})
      @fitness_history = []
      @evaluations = 0

      @logger&.info('Starting GWO algorithm...') unless @quiet

      # Initialize the positions of the wolves
      positions = @start_population || initialize_population

      # Initialize the fitness of the wolves
      fitness = evaluate(positions, func, params)
      

      iter_best = fitness.max

      @fitness_history << iter_best

      iter = 0
      # overall_best to keep track of the best fitness value and the corresponding position
      overall_best = {fitness: iter_best, position: positions[fitness.index(iter_best)]}

      # Main loop of the GWO algorithm
      begin
        iter += 1
        # Update the positions of the wolves
        positions = update_positions(positions, fitness, iter)
        # Update the fitness of the wolves
        fitness = evaluate(positions, func, params)

        iter_best = fitness.max

        if iter_best > overall_best[:fitness]
          overall_best = {fitness: iter_best, position: positions[fitness.index(iter_best)]}
        end

        # Update the best positions
        @fitness_history << overall_best[:fitness]
        @logger&.debug("Best fitness: #{iter_best}") unless @quiet

      end until @exit_condition.call(iter, overall_best)

      overall_best
    end

    def update_positions(positions, fitness, iteration)
      # get the alpha, beta, and delta wolves
      alpha, beta, delta = find_alpha_beta_delta(fitness)
      alpha = positions[alpha]
      beta = positions[beta]
      delta = positions[delta]

      # a is decreased during the iterations from 2 to 0, as in the grey wolf
      # paper (and stays at 0 if the search goes on after @max_iterations)
      a = [2 - iteration * (2.0 / @max_iterations), 0.0].max

      positions.map do |pos|
        new_positions = []
        @dimensions.times do |i|
          a1, c1 =  a * (2 * @random.rand - 1), 2 * @random.rand
          d_alpha = (c1 * alpha[i] - pos[i]).abs
          x1 = alpha[i] - a1 * d_alpha

          a2, c2 = a * (2 * @random.rand - 1), 2 * @random.rand
          d_beta = (c2 * beta[i] - pos[i]).abs
          x2 = beta[i] - a2 * d_beta

          a3, c3 = a * (2 * @random.rand - 1), 2 * @random.rand
          d_delta = (c3 * delta[i] - pos[i]).abs
          x3 = delta[i] - a3 * d_delta
          new_positions[i] = (x1 + x2 + x3) / 3.0
          # clip the new position to the boundary of the search space
          next unless @constraints
          lb = @constraints[:min][i]
          ub = @constraints[:max][i]
          new_positions[i] = ub if new_positions[i] > ub
          new_positions[i] = lb if new_positions[i] < lb
        end
        new_positions
      end
    end

    # returns the indices of the alpha, beta and delta wolves: the three
    # distinct wolves with the highest fitness (with equal fitness values, the
    # first ones in the population)
    def find_alpha_beta_delta(fitness)
      fitness.each_index.sort_by { |i| [-fitness[i], i] }.first(3)
    end

    def distance(pos1, pos2)
      Math.sqrt(pos1.zip(pos2).map { |x, y| (x - y) ** 2 }.reduce(:+))
    end

    private

    # evaluates the target function on the positions of the wolves
    # (sequentially, with threads or with child processes, see Evaluation)
    def evaluate(positions, func, params)
      fitness = Evaluation.map(positions, func,
                               concurrent: params[:concurrent], processes: params[:processes])
      @evaluations += fitness.size
      fitness
    end
  end
end
