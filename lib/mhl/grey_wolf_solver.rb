require 'erv'
require 'logger'
require 'concurrent'
require 'mhl/evaluation'
require 'mhl/genetic_operators_utils'

# Grey Wolf Optimizer (GWO) is a population-based optimization algorithm
# that is inspired by the social hierarchy and hunting behavior of grey wolves.
# Seyedali Mirjalili, Seyed Mohammad Mirjalili, Andrew Lewis, Grey Wolf Optimizer,
# Advances in Engineering Software, Volume 69, March 2014, Pages 46-61.


module MHL
  class GreyWolfSolver 
    # best_positions: the best fitness after each iteration
    # evaluations: number of evaluations of the target function in the last run
    attr_reader :best_positions, :evaluations

    def initialize(opts)
      @population_size = opts[:population_size].to_i
      unless @population_size and @population_size.even?
        raise ArgumentError, 'Even population size required!'
      end

      @exit_condition   = opts[:exit_condition]
      # extract from the exit condition the number of iterations
      @max_iterations = opts[:iterations] || 100
      @start_population = opts[:start_population]
      # Initialize constraints
      @constraints = opts[:constraints]
      # seed: (an integer) or random: (a Random instance) makes the search
      # reproducible: every random choice of the solver comes from this
      # generator. Without them, a new generator is used (not Ruby's global one,
      # so that a target function calling srand does not affect the search).
      @random = GeneticOperatorsUtils.random_from_options(opts) || Random.new
      @dimensions = opts[:dimensions]
      @best_positions = []
      @evaluations = 0

      # A constraint is an array of two elements: [min, max]
      # @constraints is an array of constraints for each dimension of the search space 
      case opts[:logger]
      when :stdout
        @logger = Logger.new(STDOUT)
      when :stderr
        @logger = Logger.new(STDERR)
      else
        @logger = opts[:logger]
      end

      @quiet = opts[:quiet]

      if @logger && opts[:log_level]
        @logger.level = opts[:log_level]
      end

    end

    def initialize_poupulation
      # Initialize the population according to the constraints 
      population = []
      
      if @constraints
        @population_size.times do
          min = @constraints[:min]
          max = @constraints[:max]
          population << min.zip(max).map do |min_i, max_i|
            min_i + @random.rand * (max_i - min_i)
          end
        end
      else
        # no constraints are given here, therefore we assume that wolves 
        # are going to be initialized in the range [0, 1]
        @population_size.times do
          population << @random.rand
        end
      end
      population
    end

    # Implements the GWO algorithm and solve
    #
    # Like the other solvers, it evaluates the target function in N child
    # processes with processes: N, or in multiple threads with concurrent: true
    # (see Evaluation).
    def solve(func, params={})
      @evaluations = 0

      @logger&.info('Starting GWO algorithm...') unless @quiet

      # Initialize the positions of the wolves
      positions = @start_population || initialize_poupulation 

      # Initialize the fitness of the wolves
      fitness = evaluate(positions, func, params)
      
      iter_best = fitness.min

      best_positions << iter_best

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

        iter_best = fitness.min

        if iter_best < overall_best[:fitness]
          overall_best = {fitness: iter_best, position: positions[fitness.index(iter_best)]}
        end

        # Update the best positions
        @best_positions << overall_best[:fitness]
        @logger&.debug("Best fitness: #{iter_best}") unless @quiet

      end while @exit_condition.nil? || !@exit_condition.call(iter, overall_best)

      overall_best
    end

    def update_positions(positions, fitness, iteration)
      # get the alpha, beta, and delta wolves
      alpha, beta, delta = find_alpha_beta_delta(fitness)
      alpha = positions[alpha]
      beta = positions[beta]
      delta = positions[delta]

      #warn "alpha: #{alpha}, beta: #{beta}, delta: #{delta}"

      positions.map do |pos|
        new_positions = []
        # a is decreased during the iterations from 2 to 0
        # as in the grey wolf paper
        a = 2 - iteration * (2.0 / @max_iterations)
        @dimensions.times do |i|
          a1, c1 =  a * (2 * @random.rand - 1), 2 * @random.rand
          d_alpha = (c1 * alpha[i] - pos[i]).abs
          #warn "d_alpha: #{d_alpha}"
          x1 = alpha[i] - a1 * d_alpha

          a2, c2 = a * (2 * @random.rand - 1), 2 * @random.rand
          d_beta = (c2 * beta[i] - pos[i]).abs
          #warn "d_beta: #{d_beta}"
          x2 = beta[i] - a2 * d_beta

          a3, c3 = a * (2 * @random.rand - 1), 2 * @random.rand
          d_delta = (c3 * delta[i] - pos[i]).abs
          #warn "d_delta: #{d_delta}"
          x3 = delta[i] - a3 * d_delta
          new_positions[i] = (x1 + x2 + x3) / 3.0
          # clip the new position to the boundary of the search space 
          lb = @constraints[:min][i]
          ub = @constraints[:max][i]
          new_positions[i] = ub if new_positions[i] > ub
          new_positions[i] = lb if new_positions[i] < lb
        end
        new_positions
      end
    end

    def find_alpha_beta_delta(fitness)
      alpha = fitness.index(fitness.min)
      beta = fitness.index(fitness.reject.with_index { |_, i| i == alpha }.min)
      delta = fitness.index(fitness.reject.with_index { |_, i| i == alpha || i == beta }.min)
      [alpha, beta, delta]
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
